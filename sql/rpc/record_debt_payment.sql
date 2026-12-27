-- record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric,
--   p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL, p_change_amount numeric DEFAULT 0,
--   p_change_id_currency bigint DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   A customer pays back all or part of the debt of one bill (DEBT RULE, BILL DEBT RULE). The bill
--            itself does not change; what the customer owes and the drawer do. Change given back with it (0258,
--            CHANGE GIVEN BACK RULE): cash only; in the payment's own currency one debt payment row of what stays; in
--            another currency the debt payment row, then a linked change row (type 'debt_payment', is_change, negative,
--            cash). Example: Ahmed owes 15,000 IQD and hands Lana $20 (26,200 at 1,310); she gives 11,200 IQD back:
--            $20 into the dollar drawer, 11,200 IQD out of the dinar drawer, and his 15,000 is paid. The change in another
--            currency counts exactly what the debt got above what was owed when within one cent of it (app.change_base, read
--            by fill_base: CHANGE CURRENCY RULE, 0278), and the debt payment row takes off the same (app.payment_change_base,
--            0280), so the debt ends at exactly 0. Example: 20,000 IQD on a 15,000 debt, $3.82 or $3.81 back counts 5,000.
-- INPUTS:    p_request_key; the business customer; the bill whose debt is paid; the money (amount, currency, method); a note;
--            the change given back (amount, currency; 0 = none, empty currency = the payment's)
-- OUTPUT:    {"id": the debt payment row, "change": the change row or null}
-- TABLES:    reservation, business_customer (lock), reservation_transaction (insert), log
-- LOCKS:     business lock and staff row, request_key; the bill, then the customer, FOR UPDATE
-- CHECKS:    permission 'take_payment'; bill and customer in this business (NOT_FOUND); amount > 0 and change 0 or more
--            (NEGATIVE_VALUE); a method (INVALID_VALUE); change only for cash (CHANGE_NEEDS_CASH); currencies active
--            (NOT_FOUND); change worth less than the money handed over (INVALID_VALUE); what stays not more than is owed
--            on that bill (DEBT_OVERPAY, by trigger: a debt payment has no tip, so the rest goes back as change)
-- CALLED BY: customers page, payment screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, CHANGE_NEEDS_CASH, DEBT_OVERPAY,
--            INSUFFICIENT_FUNDS (the drawer cannot give the change), RATE_MISSING, AMOUNT_DECIMALS, NUMBER_TOO_BIG (fn_check_amount)

CREATE FUNCTION public.record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric,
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
