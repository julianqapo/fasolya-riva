-- 0436_money_rounding_and_supplier_refund_guards.sql
-- RUNS ON: both
--
-- WHAT:    1. Prevents cross-currency cent-step snapping when nothing is left to pay on a bill or debt:
--             - fn_take_payment sets app.payment_change_base and app.change_base only when COALESCE(p_pay_for,
--               r.final_total - r.paid) > 0, so a payment with cross-currency change on an already-paid or overpaid
--               bill never snaps down and erases overpayment credit.
--             - record_debt_payment refuses with DEBT_OVERPAY immediately when fn_bill_open_debt(...) <= 0, before
--               any change snap can make payment and change cancel out to 0.
--             - trg_reservation_transaction_fill_base requires raw remaining bill balance (final_total - paid) > 0
--               and raw open debt > 0 before adding app.payment_change_base and applying the cent-step cap.
--             - trg_reservation_transaction_overpay_debt adds app.payment_change_base only when raw open debt > 0.
--          2. Caps supplier refunds and cancelled supplier payments against actual money paid (excluding write_off):
--             - trg_invoice_transaction_overpay checks SUM(amount_in_invoice_currency) FILTER (WHERE type IN
--               ('payment', 'refund')) + v_amt >= 0 for negative payment/refund rows, refusing REFUND_TOO_BIG when
--               a refund tries to draw from a write_off or a payment cancel would leave net money paid below 0.
--          3. Adds the symmetric foreign-currency cent-step rounding cap for supplier refunds:
--             - trg_invoice_transaction_fill_base snaps a foreign-currency supplier refund within 1 cent of the
--               refundable money paid (LEAST(total paid, money paid)) to -v_refundable so refunding the exact
--               foreign amount paid does not fail with REFUND_TOO_BIG or leave stuck pennies on invoice.amount_paid.
-- WHY:     Cross-currency snapping on 0-left / overpaid bills erased customer credit and bypassed DEBT_OVERPAY on
--          0-debt bills; supplier refunds could turn write_off invoices into cash withdrawals; foreign-currency
--          supplier refunds lacked the 1-cent rounding cap that payments and write-offs already have.
-- SAFE:    Replaces six existing functions with unchanged signatures; no table columns or saved rows change.
-- MATCHES: sql/rpc/fn_take_payment.sql, sql/rpc/record_debt_payment.sql,
--          sql/triggers/fn_reservation_transaction_fill_base.sql,
--          sql/triggers/fn_reservation_transaction_overpay_debt.sql,
--          sql/triggers/fn_invoice_transaction_overpay.sql,
--          sql/triggers/fn_invoice_transaction_fill_base.sql

-- rpc/fn_take_payment.sql
CREATE OR REPLACE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_change_amount numeric, p_change_id_currency bigint,
  p_tip_amount numeric, p_keep_change boolean, p_note text, p_pay_for numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  r public.reservation%ROWTYPE; v_pay numeric := p_amount; v_tip numeric := COALESCE(p_tip_amount, 0);
  v_change numeric := COALESCE(p_change_amount, 0); v_ccur bigint := COALESCE(p_change_id_currency, p_id_currency);
  v_left numeric; v_target numeric; v_cbase numeric := 0; v_rate numeric;
  v_pay_id bigint; v_change_id bigint; v_tip_id bigint; v_got numeric;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR v_change < 0 OR v_tip < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0, change and tip 0 or more', 'reservation', p_id_reservation);
  END IF;
  -- NUMBER LIMIT RULE (0144): before any arithmetic on them
  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  PERFORM public.fn_check_amount(v_change, 'reservation', p_id_reservation);
  PERFORM public.fn_check_amount(v_tip, 'reservation', p_id_reservation);
  -- what this money pays for (0232; with all the change back too, 0281): above 0, and not more than is left now. More than
  -- is left means the cashier saw an older bill (another tablet paid meanwhile): refused, so the extra is never counted
  -- against the wrong amount. Example: 21,500 typed for Sara's share, but Omar paid 15,000 on the other tablet.
  IF p_pay_for IS NOT NULL THEN
    IF p_pay_for <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'what this money pays for must be more than 0', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(p_pay_for, 'reservation', p_id_reservation);
    IF p_pay_for > r.final_total - r.paid THEN
      PERFORM public.fn_raise('BILL_CHANGED', pg_catalog.format('only %s is left to pay now, not %s: look at the bill again',
        r.final_total - r.paid, p_pay_for), 'reservation', p_id_reservation);
    END IF;
  END IF;
  -- keep the change goes with change given back (0229: "give 200 back, keep the rest"), never with a tip typed apart
  IF p_payment_method IS NULL OR (COALESCE(p_keep_change, false) AND v_tip > 0) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method, and either keep the change or type a tip', 'reservation', p_id_reservation);
  END IF;
  -- CHANGE GIVEN BACK RULE (0096): change is cash out of the drawer, so it is given only for cash handed over. A card or
  -- transfer is charged the exact amount. Why: "$100 by card, 116,000 IQD change" took cash out for a card never swiped.
  IF v_change > 0 AND p_payment_method <> 'cash' THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', 'change is given back only for a cash payment; charge the card the exact amount',
      'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  IF v_change > 0 THEN
    PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = v_ccur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', v_ccur), 'currency', v_ccur);
    END IF;
  END IF;
  -- change in another currency, in the base: the payment covers what is left plus it (the rounding cap aims there too)
  IF v_change > 0 AND v_ccur <> p_id_currency THEN
    v_cbase := public.fn_to_base(v_change, public.fn_current_rate(p_id_business, v_ccur));
    -- change worth as much as the money handed over or more, both at the owner's rates, is refused (0230): the table's
    -- trg_reservation_transaction_change_cash holds it too. Why: "$1 cash, 100,000 IQD change" took cash from the drawer.
    IF v_cbase >= public.fn_to_base(p_amount, public.fn_current_rate(p_id_business, p_id_currency)) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF COALESCE(p_keep_change, false) THEN
    -- the part of the bill this money pays for (0232): the rest goes on a debt, a write-off or another payer
    v_left := COALESCE(p_pay_for, r.final_total - r.paid);
    IF v_left <= 0 THEN
      -- nothing left to pay: all of it is the tip, and no change comes out of a tip
      IF v_change > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'nothing is left to pay on this bill: give no change, the money is a tip', 'reservation', p_id_reservation);
      END IF;
      v_pay := 0; v_tip := p_amount;
    ELSE
      -- TIP RULE: the payment covers what is left plus the change given back (0229); the rest of what was handed over is the tip
      -- (change in the same currency is netted from the payment below, so here it is only taken off what was handed over)
      v_target := v_left + v_cbase;
      v_rate := public.fn_current_rate(p_id_business, p_id_currency);
      IF public.fn_to_base(p_amount - CASE WHEN v_ccur = p_id_currency THEN v_change ELSE 0 END, v_rate) > v_target THEN
        -- in the base currency (v_rate = 1), v_target is already exact (0417: 3-decimal totals split with zero drift);
        -- in another currency, find the smallest amount in steps of 0.01 (CENT STEP RULE, 0244, 0418, 0420) whose rounded
        -- value covers v_target (rounded to 8 decimals first to absorb 15-decimal rate rounding without shifting weak
        -- currencies, then stepped down by 0.01 if fn_to_base overshoots v_target and one cent less already rounds to it)
        IF v_rate = 1 THEN
          v_pay := v_target;
        ELSE
          v_pay := GREATEST(pg_catalog.ceil(pg_catalog.round(v_target / v_rate, 8) * 100) / 100, 0.01);
          WHILE public.fn_to_base(v_pay, v_rate) < v_target LOOP v_pay := v_pay + 0.01; END LOOP;
          WHILE v_pay > 0.01 AND public.fn_to_base(v_pay, v_rate) > v_target
                AND public.fn_to_base(v_pay - 0.01, v_rate) >= v_target LOOP
            v_pay := v_pay - 0.01;
          END LOOP;
        END IF;
        IF v_ccur = p_id_currency THEN v_pay := v_pay + v_change; END IF;   -- handed over = payment + change + tip
        v_pay := LEAST(v_pay, p_amount);
        v_tip := p_amount - v_pay;
      END IF;
    END IF;
  END IF;
  IF v_change > 0 AND v_ccur = p_id_currency THEN
    -- the same currency: one payment row of what stays (CHANGE GIVEN BACK RULE)
    v_pay := v_pay - v_change;
    v_change := 0;
    IF v_pay <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF v_pay > 0 THEN
    IF r.is_discharged THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    -- for this one row the rounding cap aims at what is left plus the change in another currency (fill_base, 0229), and with
    -- what this money pays for at that part only (0264: the cap moves down by what stays for the debt, write-off or other
    -- payer). Why: aimed at all that was left, a dollar share was saved above its part and the bill could not close. Example:
    -- 15,000 left, $10 keep the change for a 10,000 share: saved 10,008.4, and the 5,000 debt then found only 4,991.6 left.
    -- 0436: never set app.payment_change_base when nothing is left to pay (v_left <= 0), so a foreign payment with change on
    -- an already-paid or overpaid open bill never snaps down and erases overpayment credit.
    v_left := COALESCE(p_pay_for, r.final_total - r.paid);
    PERFORM pg_catalog.set_config('app.payment_change_base',
      CASE WHEN v_left > 0 THEN (COALESCE(p_pay_for - (r.final_total - r.paid), 0) + v_cbase)::text ELSE '' END, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'payment', p_payment_method, v_pay, 0, p_id_staff, p_note)
    RETURNING id INTO v_pay_id;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
  END IF;
  IF v_change > 0 THEN
    -- CHANGE CURRENCY RULE (0277): the extra all back in another currency rounds to its cent, so it counts exactly what the
    -- bill got above what was left when within one cent of it (fill_base reads app.change_base for this one row). Why:
    -- counted at its rounded value, 20,000 IQD on 15,000 with $3.82 back left the bill paid 14,995.8, and it could not close.
    -- Against what this money pays for when it settles one share (0281). Why: measured against the whole bill, Sara's share
    -- paid with $3.82 back counted 5,004.2, and Ahmed's 15,000 on the tab no longer fitted what was left (BILL_UNPAID).
    -- 0436: only when something was left to pay (v_left > 0), so an already-paid or overpaid open bill never snaps change
    -- above the payment and wipes out overpayment credit.
    IF NOT COALESCE(p_keep_change, false) AND v_pay_id IS NOT NULL THEN
      v_left := COALESCE(p_pay_for, r.final_total - r.paid);
      IF v_left > 0 THEN
        SELECT amount_in_base_currency - v_left INTO v_got
          FROM public.reservation_transaction WHERE id_business = p_id_business AND id = v_pay_id;
        PERFORM pg_catalog.set_config('app.change_base', CASE WHEN v_got > 0 THEN v_got::text ELSE '' END, true);
      END IF;
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_ccur, 1, 'refund', 'cash', true, v_pay_id, -v_change, 0, p_id_staff, 'change')
    RETURNING id INTO v_change_id;
    PERFORM pg_catalog.set_config('app.change_base', '', true);
  END IF;
  IF v_tip > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'tip', p_payment_method, v_tip, 0, p_id_staff, p_note)
    RETURNING id INTO v_tip_id;
  END IF;
  RETURN pg_catalog.jsonb_build_object('payment', v_pay_id, 'change', v_change_id, 'tip', v_tip_id);
END
$$;
ALTER FUNCTION public.fn_take_payment(bigint, bigint, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_take_payment(bigint, bigint, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) FROM PUBLIC;

-- rpc/record_debt_payment.sql
CREATE OR REPLACE FUNCTION public.record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL, p_change_amount numeric DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_change_id bigint; v_pay numeric := p_amount;
  v_change numeric := COALESCE(p_change_amount, 0); v_ccur bigint := COALESCE(p_change_id_currency, p_id_currency); v_cbase numeric := 0;
  v_owed0 numeric; v_got numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  -- the change joins the request's fingerprint only when there is one, so a tap from before 0258 keeps its fingerprint
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_debt_payment', pg_catalog.jsonb_build_object(
    'bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method)
    || CASE WHEN v_change <> 0 THEN pg_catalog.jsonb_build_object('ch', v_change, 'cc', v_ccur) ELSE '{}'::jsonb END);
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  PERFORM public.fn_check_amount(v_change, 'reservation', NULL);
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR v_change < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0, the change 0 or more', 'business_customer', p_id_business_customer);
  END IF;
  IF p_payment_method IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method', 'business_customer', p_id_business_customer);
  END IF;
  -- CHANGE GIVEN BACK RULE (0096): change is cash out of the drawer, given only for cash handed over
  IF v_change > 0 AND p_payment_method <> 'cash' THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', 'change is given back only for a cash payment; charge the card the exact amount',
      'business_customer', p_id_business_customer);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  IF v_change > 0 THEN
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_ccur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', v_ccur), 'currency', v_ccur);
    END IF;
  END IF;
  IF v_change > 0 AND v_ccur <> p_id_currency THEN
    -- another currency: both at the owner's rates, the change worth less than the money handed over (0230), as on a bill
    v_cbase := public.fn_to_base(v_change, public.fn_current_rate(l.o_id_business, v_ccur));
    IF v_cbase >= public.fn_to_base(p_amount, public.fn_current_rate(l.o_id_business, p_id_currency)) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'business_customer', p_id_business_customer);
    END IF;
  ELSIF v_change > 0 THEN
    -- the same currency: one debt payment row of what stays (CHANGE GIVEN BACK RULE)
    v_pay := p_amount - v_change; v_change := 0;
    IF v_pay <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'business_customer', p_id_business_customer);
    END IF;
  END IF;
  -- for this one row the overpay check, the rounding cap and the customer's debt count only what stays: the money handed
  -- over minus the change that follows it (app.payment_change_base, read by fill_base, overpay_debt and the debt trigger)
  v_owed0 := public.fn_bill_open_debt(l.o_id_business, p_id_reservation, p_id_business_customer);   -- what was owed before it
  -- BILL DEBT RULE (0436): a bill with no open debt for this customer must be refused immediately before any change snap
  -- runs, so cross-currency change within one cent of the payment cannot net to 0 and bypass DEBT_OVERPAY.
  IF v_owed0 <= 0 THEN
    PERFORM public.fn_raise('DEBT_OVERPAY',
      pg_catalog.format('debt overpay: bill %s owes %s, attempted %s', p_id_reservation, v_owed0, v_pay),
      'business_customer', p_id_business_customer);
  END IF;
  IF v_cbase > 0 THEN
    -- CHANGE CURRENCY RULE (0280, 0417): the change counts what the debt got above what was owed when within one cent of it,
    -- here as well as on the change row, so the payment, the overpay check and the debt all take off exactly what was owed.
    -- Why: counted at the owner's rate here but at the extra on the change row, 20,000 IQD on a 15,000 debt with $3.82 back
    -- (5,004.2) left 4.2 owed on the Customers page, and $3.81 back (4,991.1) was refused as an overpay.
    v_got := public.fn_to_base(v_pay, public.fn_current_rate(l.o_id_business, p_id_currency)) - v_owed0;
    IF v_got > 0 AND v_change >= 0.01 AND public.fn_current_rate(l.o_id_business, v_ccur) <> 1
       AND public.fn_to_base(v_change - 0.01, public.fn_current_rate(l.o_id_business, v_ccur)) < v_got
       AND public.fn_to_base(v_change + 0.01, public.fn_current_rate(l.o_id_business, v_ccur)) > v_got THEN
      v_cbase := v_got;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.payment_change_base', v_cbase::text, true);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, p_id_currency, 1, 'debt_payment', p_payment_method, v_pay, 0, p_id_business_customer,
    l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
  IF v_change > 0 THEN
    -- CHANGE CURRENCY RULE (0278): the change in another currency, rounded to its cent, counts exactly what the debt got above
    -- what was owed when within one cent of it. Why: counted at $3.82 = 5,004.2, a 15,000 debt paid with 20,000 stayed 4.2 owed.
    SELECT amount_in_base_currency - v_owed0 INTO v_got FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = v_id;
    PERFORM pg_catalog.set_config('app.change_base', CASE WHEN v_got > 0 THEN v_got::text ELSE '' END, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_ccur, 1, 'debt_payment', 'cash', true, v_id, -v_change, 0, p_id_business_customer,
      l.o_id_staff, 'change')
    RETURNING id INTO v_change_id;
    PERFORM pg_catalog.set_config('app.change_base', '', true);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_payment', 'amount', v_pay, 'id_currency', p_id_currency, 'id_business_customer', p_id_business_customer,
    'change', v_change, 'change_currency', CASE WHEN v_change > 0 THEN v_ccur END), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id, 'change', v_change_id));
END
$$;
ALTER FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text, numeric, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text, numeric, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text, numeric, bigint) TO authenticated;

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_raw_left numeric; v_left numeric; v_raw_owed numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE; v_rate numeric; v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'reservation_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  -- WRONG RATE CORRECTION RULE (0274): correct_transaction asked for today's rate (app.correction_todays_rate), for a row saved
  -- while the owner's rate was mistyped: the copy and its change take today's rate like a new row
  IF NEW.id_corrected_transaction IS NOT NULL AND COALESCE(pg_catalog.current_setting('app.correction_todays_rate', true), '') <> 'on' THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction;
    IF FOUND AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount THEN
      NEW.exchange_rate := o.exchange_rate;
      NEW.amount_in_base_currency := o.amount_in_base_currency;
      RETURN NEW;
    END IF;
    IF FOUND AND o.id_currency = NEW.id_currency THEN v_rate := o.exchange_rate; END IF;
  END IF;
  -- CORRECTION RATE RULE (0271): a corrected amount in the same currency keeps the row's own rate, the one the money was
  -- handed over at; only a change of currency takes today's. Example: $11.46 paid a 15,000 bill at 1,310; the dollar is now
  -- 1,320; fixed to $11.45, today's rate made it 15,114 and refunded 114 when the guest was really 0.5 short.
  NEW.exchange_rate := COALESCE(v_rate, public.fn_current_rate(NEW.id_business, NEW.id_currency));
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'reservation_transaction', NULL);
  END IF;
  IF NEW.type = 'payment' THEN
    -- the cap aims at what is left plus the change given back with this payment in another currency, which fn_take_payment
    -- sets for this one row (app.payment_change_base, 0229). Why: aimed at what is left alone, a whole-dollar payment was cut
    -- to the bill and the change then left it short. Example: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500.
    -- 0417/0436: never in the base currency (rate = 1), never when nothing is left on the bill itself (v_raw_left <= 0)
    -- or target v_left <= 0, never when amount < 0.01.
    SELECT final_total - paid INTO v_raw_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    v_left := v_raw_left + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.exchange_rate <> 1 AND v_raw_left > 0 AND v_left > 0 AND NEW.amount >= 0.01
       AND v_base > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      v_base := v_left;
    END IF;
  ELSIF NEW.type IN ('refund', 'debt_payment') AND NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.change_base', true), '') <> '' THEN
    -- CHANGE CURRENCY RULE (0277, debt payments 0278): all the extra back in another currency counts exactly what the bill
    -- or the debt got above what was left (app.change_base, set by fn_take_payment or record_debt_payment for this one row)
    -- when within one cent of it. Example: 20,000 IQD on a 15,000 bill, $3.82 back at 1,310 (5,004.2) counts 5,000, so the
    -- bill is paid exactly 15,000. Before the debt payment branch, which a debt payment's change row would enter first.
    v_left := NULLIF(pg_catalog.current_setting('app.change_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      v_base := -v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    -- the cap aims at what is owed plus the change given back with this debt payment in another currency (0258),
    -- only when open debt is actually > 0 (0436)
    v_raw_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer);
    v_owed := v_raw_owed + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.exchange_rate <> 1 AND v_raw_owed > 0 AND v_owed > 0 AND NEW.amount >= 0.01
       AND v_base > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      v_base := v_owed;
    END IF;
  ELSIF ((NEW.type = 'refund' AND NOT NEW.is_change) OR (NEW.type = 'overpayment' AND NEW.amount < 0))
        AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.refund_base', true), '') <> '' THEN
    -- REFUND CURRENCY RULE (0276, 0424): money handed back in another currency counts exactly what goes back (app.refund_base,
    -- set by fn_refund_money or refund_overpayment for this one row) when it is within one cent of it. Example: 5,000 IQD back
    -- as $3.82 at 1,310 (5,004.2) counts 5,000, so the bill (or its overpayment balance) ends exact.
    v_left := NULLIF(pg_catalog.current_setting('app.refund_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      v_base := -v_left;
    END IF;
  END IF;
  PERFORM public.fn_check_amount(v_base, 'reservation_transaction', NULL);   -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  NEW.amount_in_base_currency := v_base;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;

-- triggers/fn_reservation_transaction_overpay_debt.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_overpay_debt()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE; v_type public.reservation_transaction_type; v_res bigint; v_cust bigint;
        v_amt numeric; v_owed numeric;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_res := o.id_reservation; v_cust := o.id_business_customer; v_amt := -o.amount_in_base_currency;
  ELSE
    v_type := NEW.type; v_res := NEW.id_reservation; v_cust := NEW.id_business_customer; v_amt := NEW.amount_in_base_currency;
  END IF;
  -- PAID DEBT STAYS (0140): a debt that goes down must still cover what this customer paid or was forgiven on this bill.
  -- Example: Omar's dinner was put on Ahmed's tab by mistake and Ahmed paid 1,000 of it; moving it to Omar first would
  -- leave Ahmed's 1,000 on a bill he no longer owes. Staff cancel that payment first, then move the debt.
  IF v_type = 'debt' AND v_amt < 0 THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
    v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
    IF v_owed + v_amt < 0 THEN
      PERFORM public.fn_raise('DEBT_ALREADY_PAID',
        pg_catalog.format('bill %s: customer %s already paid part of this debt (still owed on it: %s); cancel that payment first',
          v_res, v_cust, v_owed), 'business_customer', v_cust);
    END IF;
    RETURN NEW;
  END IF;
  IF v_type NOT IN ('debt_payment', 'debt_write_off') OR v_amt <= 0 THEN
    RETURN NEW;
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
  PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
  v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
  -- a new debt payment with change given back in another currency (0258): only what stays pays the debt, so the money
  -- handed over may be worth the debt plus the change that follows it (app.payment_change_base, set by record_debt_payment
  -- for this one row). Example: $20 (26,200) for a 15,000 debt with 11,200 IQD back.
  -- 0436: only when open debt is > 0, so a bill with 0 debt always refuses DEBT_OVERPAY even if change was supplied.
  IF NEW.id_reversed_transaction IS NULL AND v_type = 'debt_payment' AND v_owed > 0 THEN
    v_owed := v_owed + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
  END IF;
  IF v_amt > v_owed THEN
    PERFORM public.fn_raise('DEBT_OVERPAY', pg_catalog.format('debt overpay: bill %s owes %s, attempted %s', v_res, v_owed, v_amt),
      'business_customer', v_cust);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_overpay_debt() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_overpay_debt() FROM PUBLIC;

-- triggers/fn_invoice_transaction_overpay.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_transaction_overpay()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  o public.invoice_transaction%ROWTYPE; v_type public.invoice_transaction_type; v_inv bigint; v_amt numeric;
  v_final numeric; v_paid numeric; v_money_paid numeric;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_inv := o.id_invoice; v_amt := -o.amount_in_invoice_currency;
  ELSE
    v_type := NEW.type; v_inv := NEW.id_invoice; v_amt := NEW.amount_in_invoice_currency;
  END IF;
  IF v_amt = 0 THEN RETURN NEW; END IF;
  SELECT final_total INTO v_final FROM public.invoice WHERE id_business = NEW.id_business AND id = v_inv FOR UPDATE;
  SELECT COALESCE(SUM(amount_in_invoice_currency), 0),
         COALESCE(SUM(amount_in_invoice_currency) FILTER (WHERE type IN ('payment', 'refund')), 0)
    INTO v_paid, v_money_paid
    FROM public.invoice_transaction
   WHERE id_business = NEW.id_business AND id_invoice = v_inv;
  IF v_amt > 0 THEN
    IF v_type = 'payment' AND NEW.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.product_finish WHERE id_business = NEW.id_business AND id_invoice = v_inv) THEN
      RETURN NEW;   -- PAYING A SUPPLIER IN ADVANCE
    END IF;
    IF v_amt > v_final - v_paid THEN
      PERFORM public.fn_raise('OVERPAY',
        pg_catalog.format('overpay: invoice final_total=%s, paid=%s, attempted=%s', v_final, v_paid, v_amt), 'invoice', v_inv);
    END IF;
  ELSE
    IF v_paid + v_amt < 0 THEN
      PERFORM public.fn_raise('REFUND_TOO_BIG', pg_catalog.format('invoice %s: paid would be %s, below zero', v_inv, v_paid + v_amt), 'invoice', v_inv);
    END IF;
    -- 0436: a supplier refund or cancelled payment may never exceed actual money paid on this invoice (write_off moved no money)
    IF v_type IN ('payment', 'refund') AND v_money_paid + v_amt < 0 THEN
      PERFORM public.fn_raise('REFUND_TOO_BIG',
        pg_catalog.format('invoice %s: money paid would be %s, below zero', v_inv, v_money_paid + v_amt), 'invoice', v_inv);
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_overpay() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_overpay() FROM PUBLIC;

-- triggers/fn_invoice_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv_cur bigint; v_left numeric; v_inv_rate numeric; v_base numeric; v_inv_amt numeric; v_refundable numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  PERFORM public.fn_check_amount(v_base, 'invoice_transaction', NULL);     -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'invoice_transaction', NULL);
  END IF;
  NEW.amount_in_base_currency := v_base;
  SELECT i.id_currency, i.final_total - i.amount_paid INTO v_inv_cur, v_left
    FROM public.invoice i
   WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice
     FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
  END IF;
  IF NEW.id_currency = v_inv_cur THEN
    NEW.amount_in_invoice_currency := NEW.amount;
  ELSE
    v_inv_rate := public.fn_current_rate(NEW.id_business, v_inv_cur);
    v_inv_amt := public.fn_from_base(v_base, v_inv_rate);
    IF NEW.amount <> 0 AND v_inv_amt = 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the invoice currency', 'invoice_transaction', NULL);
    END IF;
    -- CENT STEP RULE (0244, 0417, 0433, 0436): a payment or write-off in another currency (with a different rate)
    -- that one cent less would not cover settles exactly what is left; a refund that one cent less would not cover
    -- settles exactly what was paid in money (excluding write-offs)
    IF NEW.type IN ('payment', 'write_off') AND NEW.exchange_rate <> v_inv_rate AND v_left > 0 AND NEW.amount >= 0.01
       AND v_inv_amt > v_left
       AND public.fn_from_base(public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate), v_inv_rate) < v_left THEN
      v_inv_amt := v_left;
    ELSIF NEW.type = 'refund' AND NEW.exchange_rate <> v_inv_rate AND -NEW.amount >= 0.01 THEN
      SELECT LEAST(
               COALESCE(SUM(amount_in_invoice_currency), 0),
               COALESCE(SUM(amount_in_invoice_currency) FILTER (WHERE type IN ('payment', 'refund')), 0)
             )
        INTO v_refundable
        FROM public.invoice_transaction
       WHERE id_business = NEW.id_business AND id_invoice = NEW.id_invoice;
      IF v_refundable > 0 AND -v_inv_amt > v_refundable
         AND public.fn_from_base(public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate), v_inv_rate) < v_refundable THEN
        v_inv_amt := -v_refundable;
      END IF;
    END IF;
    PERFORM public.fn_check_amount(v_inv_amt, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0433)
    NEW.amount_in_invoice_currency := v_inv_amt;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_fill_base() FROM PUBLIC;
