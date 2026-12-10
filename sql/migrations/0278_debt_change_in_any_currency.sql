-- 0278_debt_change_in_any_currency
--
-- RUNS ON: both
-- WHAT:    A debt payment's change in another currency counts exactly what the debt got above what was owed when its
--          rounded amount is within one cent of it (CHANGE CURRENCY RULE): record_debt_payment sets app.change_base for the
--          change row; trg_reservation_transaction_fill_base reads it for a debt payment's change row too.
-- WHY:     The Customers page now lets the cashier give a debt payment's change in any currency; rounded to its cent the
--          change is worth a little more than the extra, and the debt stayed a few units owed. Example: 20,000 IQD on a
--          15,000 debt, $3.82 back at 1,310 is 5,004.2: the customer still owed 4.2.
-- SAFE:    Same signatures (CREATE OR REPLACE); saved rows keep their values.
-- MATCHES: sql/rpc/record_debt_payment.sql; sql/triggers/fn_reservation_transaction_fill_base.sql; sql/RULES.md CHANGE CURRENCY RULE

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
  ELSIF NEW.type IN ('refund', 'debt_payment') AND NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.change_base', true), '') <> '' THEN
    -- CHANGE CURRENCY RULE (0277, debt payments 0278): all the extra back in another currency counts exactly what the bill
    -- or the debt got above what was left (app.change_base, set by fn_take_payment or record_debt_payment for this one row)
    -- when within one cent of it. Example: 20,000 IQD on a 15,000 bill, $3.82 back at 1,310 (5,004.2) counts 5,000, so the
    -- bill is paid exactly 15,000. Before the debt payment branch, which a debt payment's change row would enter first.
    v_left := NULLIF(pg_catalog.current_setting('app.change_base', true), '')::numeric;
    IF public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      NEW.amount_in_base_currency := -v_left;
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

