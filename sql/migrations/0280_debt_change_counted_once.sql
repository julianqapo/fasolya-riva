-- 0280_debt_change_counted_once
--
-- RUNS ON: both
-- WHAT:    record_debt_payment passes the change in another currency to the debt payment row at what the debt got above
--          what was owed when the change is within one cent of it (app.payment_change_base), the same value 0278 gives the
--          change row (CHANGE CURRENCY RULE). The overpay check, the rounding cap and business_customer.debt then all take
--          off exactly what was owed.
-- WHY:     0278 counted the change row at the extra but the payment row still at the change's value at the owner's rate.
--          Example: Ahmed owes 15,000 IQD, hands 20,000 IQD and gets $3.82 back (5,004.2 at 1,310): his rows said 0 owed but
--          the Customers page kept 4.2, which could be neither paid nor written off (DEBT_OVERPAY) until the nightly
--          recount; with $3.81 back (4,991.1) the payment was refused as an overpay.
-- SAFE:    Same signature (CREATE OR REPLACE); saved rows keep their values, and the nightly recount already sets any
--          business_customer.debt left at 4.2 back to what its rows say.
-- MATCHES: sql/rpc/record_debt_payment.sql; sql/RULES.md CHANGE CURRENCY RULE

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
  IF v_cbase > 0 THEN
    -- CHANGE CURRENCY RULE (0280): the change counts what the debt got above what was owed when within one cent of it, here
    -- as well as on the change row, so the payment, the overpay check and the debt all take off exactly what was owed.
    -- Why: counted at the owner's rate here but at the extra on the change row, 20,000 IQD on a 15,000 debt with $3.82 back
    -- (5,004.2) left 4.2 owed on the Customers page, and $3.81 back (4,991.1) was refused as an overpay.
    v_got := public.fn_to_base(v_pay, public.fn_current_rate(l.o_id_business, p_id_currency)) - v_owed0;
    IF v_got > 0 AND public.fn_to_base(v_change - 0.01, public.fn_current_rate(l.o_id_business, v_ccur)) < v_got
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
