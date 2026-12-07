-- record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric,
--   p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   A customer pays back all or part of the debt of one bill (DEBT RULE, BILL DEBT RULE). The bill
--            itself does not change; what the customer owes and the drawer do.
-- INPUTS:    p_request_key; the business customer; the bill whose debt is paid; the money (amount, currency, method); a note
-- OUTPUT:    {"id": the debt payment row}
-- TABLES:    reservation, business_customer (lock), reservation_transaction (insert), log
-- LOCKS:     business lock and staff row, request_key; the bill, then the customer, FOR UPDATE
-- CHECKS:    permission 'take_payment'; bill and customer in this business (NOT_FOUND); amount > 0
--            (NEGATIVE_VALUE); a method (INVALID_VALUE); not more than is owed on that bill (DEBT_OVERPAY, by trigger)
-- CALLED BY: customers page, payment screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, DEBT_OVERPAY, RATE_MISSING, AMOUNT_DECIMALS

CREATE FUNCTION public.record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_debt_payment', pg_catalog.jsonb_build_object(
    'bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0', 'business_customer', p_id_business_customer);
  END IF;
  IF p_payment_method IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method', 'business_customer', p_id_business_customer);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, p_id_currency, 1, 'debt_payment', p_payment_method, p_amount, 0, p_id_business_customer,
    l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_payment', 'amount', p_amount, 'id_currency', p_id_currency, 'id_business_customer', p_id_business_customer), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text) TO authenticated;
