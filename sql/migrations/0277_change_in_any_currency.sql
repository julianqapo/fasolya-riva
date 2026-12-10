-- 0277_change_in_any_currency
--
-- RUNS ON: both
-- WHAT:    Change given back in another currency, with all the extra going back (no keep the change), counts exactly what
--          the bill got above what was left when its rounded amount is within one cent of it (CHANGE CURRENCY RULE):
--          fn_take_payment sets app.change_base for the change row, read by trg_reservation_transaction_fill_base.
--          correct_transaction's rounding cap counts each change at the base its copy keeps (its own, unless revalued).
-- WHY:     The Bill page now lets the cashier give change in any currency; rounded to its cent the change is worth a few
--          dinars more or less than the extra, so the bill was left short or over. Example: 20,000 IQD on a 15,000 bill,
--          $3.82 back at 1,310 is 5,004.2: the bill showed 14,995.8 paid and could not close.
-- SAFE:    Same signatures (CREATE OR REPLACE); saved rows keep their values.
-- MATCHES: sql/rpc/fn_take_payment.sql; sql/rpc/correct_transaction.sql; sql/triggers/fn_reservation_transaction_fill_base.sql;
--          sql/RULES.md CHANGE CURRENCY RULE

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
  -- what this money pays for (0232): only to split keep the change, and above 0
  IF p_pay_for IS NOT NULL THEN
    IF NOT COALESCE(p_keep_change, false) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'what this money pays for goes only with keep the change', 'reservation', p_id_reservation);
    END IF;
    IF p_pay_for <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'what this money pays for must be more than 0', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(p_pay_for, 'reservation', p_id_reservation);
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
    v_left := r.final_total - r.paid;
    -- the part of the bill this money pays for (0232): the rest goes on a debt, a write-off or another payer. More than is
    -- left now means the cashier saw an older bill (another tablet paid meanwhile): refused, so the extra is never
    -- counted against the wrong amount. Example: 21,500 typed for Sara's share, but Omar paid 15,000 on the other tablet.
    IF p_pay_for IS NOT NULL THEN
      IF p_pay_for > v_left THEN
        PERFORM public.fn_raise('BILL_CHANGED', pg_catalog.format('only %s is left to pay now, not %s: look at the bill again', v_left, p_pay_for),
          'reservation', p_id_reservation);
      END IF;
      v_left := p_pay_for;
    END IF;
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
        -- the smallest amount in this currency, in steps of 0.01 (CENT STEP RULE, 0244), that covers the target; the rest
        -- is the tip. Example: 65,000 IQD left at 1,310, $60 handed over: payment $49.62, tip $10.38.
        -- Worked out in one step (0273): fn_to_base rounds to 0.001, so x covers the target exactly when x × rate is at least
        -- target − 0.0005. The two loops below only fix the last cent of the division, 0 or 1 rounds. Why: started from
        -- target ÷ rate, a currency far weaker than the base walked down about 0.05 ÷ rate cents, one round each, while
        -- every tablet waited for the business lock. Example: base dollars, rials at 0.000001: 50,000 rounds per payment.
        v_pay := GREATEST(pg_catalog.ceil((v_target - 0.0005) / v_rate * 100) / 100, 0.01);
        WHILE v_pay > 0.01 AND public.fn_to_base(v_pay - 0.01, v_rate) >= v_target LOOP v_pay := v_pay - 0.01; END LOOP;
        WHILE public.fn_to_base(v_pay, v_rate) < v_target LOOP v_pay := v_pay + 0.01; END LOOP;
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
    PERFORM pg_catalog.set_config('app.payment_change_base',
      (COALESCE(p_pay_for - (r.final_total - r.paid), 0) + v_cbase)::text, true);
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
    IF NOT COALESCE(p_keep_change, false) AND v_pay_id IS NOT NULL THEN
      SELECT amount_in_base_currency - (r.final_total - r.paid) INTO v_got
        FROM public.reservation_transaction WHERE id_business = p_id_business AND id = v_pay_id;
      PERFORM pg_catalog.set_config('app.change_base', CASE WHEN v_got > 0 THEN v_got::text ELSE '' END, true);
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

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_left numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE; v_rate numeric;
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
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.type = 'payment' THEN
    -- the cap aims at what is left plus the change given back with this payment in another currency, which fn_take_payment
    -- sets for this one row (app.payment_change_base, 0229). Why: aimed at what is left alone, a whole-dollar payment was cut
    -- to the bill and the change then left it short. Example: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500.
    SELECT final_total - paid + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0) INTO v_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    IF NEW.amount_in_base_currency > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      NEW.amount_in_base_currency := v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    -- the cap aims at what is owed plus the change given back with this debt payment in another currency (0258)
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer)
      + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.amount_in_base_currency > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      NEW.amount_in_base_currency := v_owed;
    END IF;
  ELSIF NEW.type = 'refund' AND NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.change_base', true), '') <> '' THEN
    -- CHANGE CURRENCY RULE (0277): all the extra back in another currency counts exactly what the bill got above what was
    -- left (app.change_base, set by fn_take_payment for this one row) when within one cent of it. Example: 20,000 IQD on a
    -- 15,000 bill, $3.82 back at 1,310 (5,004.2) counts 5,000, so the bill is paid exactly 15,000.
    v_left := NULLIF(pg_catalog.current_setting('app.change_base', true), '')::numeric;
    IF public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      NEW.amount_in_base_currency := -v_left;
    END IF;
  ELSIF NEW.type = 'refund' AND NOT NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.refund_base', true), '') <> '' THEN
    -- REFUND CURRENCY RULE (0276): money handed back in another currency counts exactly what goes back (app.refund_base, set
    -- by fn_refund_money for this one row) when it is within one cent of it. Example: 5,000 IQD back as $3.82 at 1,310
    -- (5,004.2) counts 5,000, so the bill ends balanced.
    v_left := NULLIF(pg_catalog.current_setting('app.refund_base', true), '')::numeric;
    IF public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      NEW.amount_in_base_currency := -v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;


-- rpc/correct_transaction.sql
CREATE OR REPLACE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount numeric, p_settle_way text, p_note text,
  p_debts jsonb DEFAULT NULL, p_revalue boolean DEFAULT false, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; o public.reservation_transaction%ROWTYPE; r public.reservation%ROWTYPE;
  v_method public.payment_method; v_cust bigint; v_cur bigint; v_amt numeric; v_new bigint; v_gap numeric; v_base bigint;
  v_settled jsonb := '{}'::jsonb; v_moves boolean; p_id_reservation bigint;
  v_changes public.reservation_transaction[]; c public.reservation_transaction; v_cbase numeric;
  v_con text; v_before jsonb; sm record; v_settle text := p_settle_way; v_rate_moves boolean := false;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('corrections');
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
      't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way, 'ds', p_debts, 'tr', p_revalue, 'rc', p_refund_id_currency));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
    -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
    PERFORM public.fn_check_amount(p_amount, NULL, NULL);
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'reservation_transaction', p_id_transaction); END IF;
    p_id_reservation := o.id_reservation;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
    END IF;
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
    IF o.is_change OR o.type IN ('write_off', 'debt_write_off') OR o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'change rows, write-offs and cancellations have nothing to correct', 'reservation_transaction', o.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
      PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
    END IF;
    v_moves := o.type IN ('payment', 'refund', 'debt_payment', 'tip');
    v_method := CASE WHEN v_moves THEN COALESCE(p_payment_method, o.payment_method) END;
    v_cust := CASE WHEN o.type IN ('debt', 'debt_payment') THEN COALESCE(p_id_business_customer, o.id_business_customer) ELSE o.id_business_customer END;
    v_cur := CASE WHEN v_moves THEN COALESCE(p_id_currency, o.id_currency) ELSE o.id_currency END;
    v_amt := CASE WHEN v_moves AND p_amount IS NOT NULL THEN CASE WHEN o.type = 'refund' THEN -pg_catalog.abs(p_amount) ELSE pg_catalog.abs(p_amount) END ELSE o.amount END;
    -- WRONG RATE CORRECTION RULE (0274): today's rate counts as a change only where it differs from the row's own rate, or
    -- from the rate of a change row given back with it
    IF COALESCE(p_revalue, false) AND v_moves THEN
      v_rate_moves := o.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, o.id_currency)
        OR EXISTS (SELECT 1 FROM public.reservation_transaction c0 WHERE c0.id_business = l.o_id_business AND c0.id_payment_transaction = o.id
                     AND c0.is_change AND c0.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, c0.id_currency));
    END IF;
    IF (p_payment_method IS NOT NULL AND NOT v_moves) OR ((p_id_currency IS NOT NULL OR p_amount IS NOT NULL) AND NOT v_moves)
       OR (COALESCE(p_revalue, false) AND NOT v_moves)
       OR (p_amount IS NOT NULL AND p_amount = 0)
       OR (v_method IS NOT DISTINCT FROM o.payment_method AND v_cust IS NOT DISTINCT FROM o.id_business_customer
           AND v_cur = o.id_currency AND v_amt = o.amount AND NOT v_rate_moves) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'nothing to correct, or this change is not allowed for this kind of row', 'reservation_transaction', o.id);
    END IF;
    IF v_cust IS DISTINCT FROM o.id_business_customer THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust AND is_active AND NOT is_deleted FOR UPDATE;
      IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', v_cust); END IF;
    END IF;
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;
    -- a currency the owner turned off has its own answer (0260, CLEAR ERRORS): the row's own currency may be off since. Example:
    -- a $50 card payment, dollars turned off, then fixed to cash: "currency not found" sent the manager looking for dollars
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('CURRENCY_INACTIVE', 'this currency is turned off: turn it on again in Settings to correct this row', 'currency', v_cur);
    END IF;

    -- CORRECTION CHECKED AT THE END RULE (0270): the drawer and the tips are checked once, on the final result, never between
    -- taking the old row out and putting the new one in. Example: a 10,000 cash debt payment moved from Ahmed to Omar after
    -- the drawer was emptied: taking Ahmed's out made the drawer −10,000 for a moment, and the right fix was refused.
    SELECT COALESCE(pg_catalog.jsonb_object_agg(id_currency::text, pg_catalog.jsonb_build_array(balance, tips)), '{}'::jsonb)
      INTO v_before FROM public.business_summary WHERE id_business = l.o_id_business;
    PERFORM pg_catalog.set_config('app.money_check_at_end', 'on', true);
    PERFORM pg_catalog.set_config('app.correction_todays_rate', CASE WHEN COALESCE(p_revalue, false) THEN 'on' ELSE '' END, true);

    -- cancel the row and its change rows, then save the corrected copy and the change again with it. The change is
    -- cancelled before the copy is saved (0258): a debt payment's change adds back to what is owed, so the copy is
    -- checked against the debt as it stands with neither (DEBT_OVERPAY otherwise refused a correct copy).
    SELECT COALESCE(pg_catalog.array_agg(c0 ORDER BY c0.id), '{}') INTO v_changes FROM public.reservation_transaction c0
     WHERE c0.id_business = l.o_id_business AND c0.id_payment_transaction = o.id AND c0.is_change AND c0.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = c0.id_business AND x.id_reversed_transaction = c0.id);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
    FOREACH c IN ARRAY v_changes LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_reversed_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, -c.amount, 0, c.id, p_note);
    END LOOP;
    -- the copy's rounding cap counts the change that goes back again with it, as a new payment's does (app.payment_change_base):
    -- a debt payment's since 0258, a bill payment's since 0275 (CORRECTION CHANGE CAP RULE). Each change at the rate its copy
    -- will take: its own, or today's when the correction counts again at today's rate (0274). Example: $20 (26,200) for a
    -- 15,000 bill with 11,195 back, saved as $200 and fixed to $20: the copy counted 26,200 and the bill 15,005; now 26,195.
    -- (0277) not revalued, each change copy keeps its own base (fill_base: same currency and amount), so its own base counts,
    -- also when it was counted exactly (CHANGE CURRENCY RULE)
    SELECT COALESCE(SUM(CASE WHEN COALESCE(p_revalue, false)
                             THEN public.fn_to_base(-x.amount, public.fn_current_rate(l.o_id_business, x.id_currency))
                             ELSE -x.amount_in_base_currency END), 0)
      INTO v_cbase FROM pg_catalog.unnest(v_changes) x;
    PERFORM pg_catalog.set_config('app.payment_change_base', CASE WHEN o.type IN ('payment', 'debt_payment') THEN v_cbase::text ELSE '' END, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_amt, 0, v_cust, o.id_staff, o.id, p_note)
    RETURNING id INTO v_new;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
    -- the change again with the copy: a bill payment's as a 'refund', a debt payment's as a 'debt_payment' of the copy's customer
    FOREACH c IN ARRAY v_changes LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
        id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, 'cash', true, v_new, c.amount, 0,
        CASE WHEN c.type = 'debt_payment' THEN v_cust END, c.id_staff, c.id, p_note);
    END LOOP;

    PERFORM pg_catalog.set_config('app.correction_todays_rate', '', true);

    SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation;
    IF r.is_discharged THEN
      v_gap := r.final_total - r.paid;
      -- WRONG RATE CORRECTION RULE (0274): only the database knows which way today's rate moved the row, so with no way
      -- given, short is written off and extra goes back the way the row was paid
      IF COALESCE(p_revalue, false) AND v_settle IS NULL THEN
        v_settle := CASE WHEN v_gap > 0 THEN 'write_off' WHEN v_gap < 0 THEN v_method::text END;
      END IF;
      SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
      IF v_gap > 0 AND v_settle = 'write_off' THEN
        -- ONE WRITE-OFF PERMISSION (0261): 'corrections', which this whole function already needs, covers the write-off too
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'write_off', v_gap, 0, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('write_off', v_gap);
      ELSIF v_gap > 0 AND v_settle = 'debt' THEN
        PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer AND is_active AND NOT is_deleted FOR UPDATE;
        IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', p_id_business_customer); END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
          id_business_customer, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'debt', v_gap, 0, p_id_business_customer, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('debt', v_gap);
      ELSIF v_gap < 0 THEN
        IF v_settle IS NULL OR v_settle NOT IN ('cash', 'card', 'transfer') THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'choose how the extra goes back: cash, card or transfer', 'reservation', o.id_reservation);
        END IF;
        v_settled := public.fn_money_back(l.o_id_business, l.o_id_staff, o.id_reservation, -v_gap, v_settle::public.payment_method, p_note, p_debts, p_refund_id_currency);
      ELSIF v_gap > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'the bill is now short: settle it as write_off or debt', 'reservation', o.id_reservation);
      END IF;
    END IF;
    -- the same two rules as trg_business_summary_no_negative_balance and _no_negative_tips, on the final result: a drawer
    -- may not end lower than it was and below 0; tips may not end below 0 when they were not
    PERFORM pg_catalog.set_config('app.money_check_at_end', '', true);
    FOR sm IN SELECT id_currency, balance, tips FROM public.business_summary WHERE id_business = l.o_id_business LOOP
      IF sm.balance < 0 AND sm.balance < COALESCE((v_before -> sm.id_currency::text ->> 0)::numeric, 0) THEN
        PERFORM public.fn_raise('INSUFFICIENT_FUNDS',
          pg_catalog.format('insufficient funds in currency %s (business %s): the drawer would be %s', sm.id_currency, l.o_id_business, sm.balance),
          'business_summary', sm.id_currency);
      END IF;
      IF sm.tips < 0 AND COALESCE((v_before -> sm.id_currency::text ->> 1)::numeric, 0) >= 0 THEN
        PERFORM public.fn_raise('TIPS_EXCEEDED',
          pg_catalog.format('tips handed out in currency %s (business %s) would be more than collected', sm.id_currency, l.o_id_business),
          'business_summary', sm.id_currency);
      END IF;
    END LOOP;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'update', pg_catalog.jsonb_build_object(
      'corrected_by', v_new, 'payment_method', v_method, 'id_business_customer', v_cust, 'id_currency', v_cur, 'amount', v_amt,
      'settled', v_settled, 'todays_rate', COALESCE(p_revalue, false), 'note', p_note), l.o_id_staff, NULL);
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
      pg_catalog.jsonb_build_object('cancelled', o.id, 'corrected', v_new, 'settled', v_settled));
EXCEPTION WHEN check_violation THEN
  -- DEBT RULE: the customer's debt table rules refuse it; give the cashier the reason and the next step (CLEAR ERRORS, 0130)
  GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
  IF v_con = 'business_customer_debt_check' THEN
    PERFORM public.fn_raise('DEBT_ALREADY_PAID', 'part of this debt was already paid: cancel that payment first', 'reservation_transaction', p_id_transaction);
  ELSIF v_con = 'business_customer_removed_no_debt_check' THEN
    PERFORM public.fn_raise('CUSTOMER_REMOVED', 'this customer was removed: their debt can no longer change', 'reservation_transaction', p_id_transaction);
  END IF;
  RAISE;
END;
END
$$;
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) TO authenticated;
