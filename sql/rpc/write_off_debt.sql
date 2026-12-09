-- write_off_debt(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric, p_note text) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Forgives all or part of a customer's debt on one bill (a customer who will never pay): a 'debt_write_off'
--            row in the base currency. No money moves and the bill does not change.
-- INPUTS:    p_request_key; the customer; the bill of that debt; how much (base currency); a note saying why
-- OUTPUT:    {"id": the row}
-- TABLES:    reservation, business_customer (lock), reservation_transaction (insert), log
-- LOCKS:     business lock and staff row, request_key; the bill, then the customer, FOR UPDATE
-- CHECKS:    permission 'corrections'; a note (NOTE_REQUIRED); bill and customer in this business (NOT_FOUND); amount > 0
--            (NEGATIVE_VALUE); not more than is owed on that bill (DEBT_OVERPAY, by trigger)
-- CALLED BY: customers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOTE_REQUIRED, NOT_FOUND, NEGATIVE_VALUE, DEBT_OVERPAY, AMOUNT_DECIMALS, NUMBER_TOO_BIG (fn_check_amount)

CREATE FUNCTION public.write_off_debt(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_base bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'write_off_debt',
    pg_catalog.jsonb_build_object('bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'customer not found', 'business_customer', p_id_business_customer); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'business_customer', p_id_business_customer); END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
    id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt_write_off', p_amount, 0, p_id_business_customer, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_write_off', 'amount', p_amount, 'id_business_customer', p_id_business_customer, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.write_off_debt(uuid, bigint, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.write_off_debt(uuid, bigint, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.write_off_debt(uuid, bigint, bigint, numeric, text) TO authenticated;
