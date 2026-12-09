-- record_expenditure(p_request_key uuid, p_id_expenditure_type bigint, p_amount numeric, p_id_currency bigint,
--   p_payment_method public.payment_method, p_id_staff_receiver bigint DEFAULT NULL, p_recipient_name text DEFAULT NULL,
--   p_note text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Records money the business spent that is not a supplier invoice (rent, a plumber). Paying a supplier's
--            invoice is record_invoice_payment, the only way that lowers what is owed.
-- INPUTS:    p_request_key; the kind; the amount (positive); its currency and method; who got it: a staff member or a name; a note
-- OUTPUT:    {"id": the row}
-- TABLES:    expenditure_type, staff, currency (read), expenditure (insert), log
-- LOCKS:     business lock and staff row, request_key; nothing more: it only adds a row (the business lock keeps two
--            adds in order)
-- CHECKS:    permission 'expenses'; an active type (NOT_FOUND); amount > 0 (NEGATIVE_VALUE); a method and a receiver (INVALID_VALUE); an active
--            currency (NOT_FOUND); a receiving staff member of this business (NOT_FOUND); cash in the drawer
--            (INSUFFICIENT_FUNDS, by trigger)
-- CALLED BY: expenses page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, INSUFFICIENT_FUNDS, RATE_MISSING, REQUEST_KEY_*, AMOUNT_DECIMALS, NUMBER_TOO_BIG (fn_check_amount)

CREATE FUNCTION public.record_expenditure(p_request_key uuid, p_id_expenditure_type bigint, p_amount numeric, p_id_currency bigint,
  p_payment_method public.payment_method, p_id_staff_receiver bigint DEFAULT NULL, p_recipient_name text DEFAULT NULL,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_expenditure', pg_catalog.jsonb_build_object('t', p_id_expenditure_type, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'r', p_id_staff_receiver, 'n', p_recipient_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'expenditure', NULL);

  PERFORM 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND id = p_id_expenditure_type AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'expense type not found', 'expenditure_type', p_id_expenditure_type); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'expenditure', NULL); END IF;
  IF p_payment_method IS NULL OR (p_id_staff_receiver IS NULL AND NULLIF(pg_catalog.btrim(p_recipient_name), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how it was paid and who got the money', 'expenditure', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  IF p_id_staff_receiver IS NOT NULL THEN
    PERFORM 1 FROM public.staff WHERE id_business = l.o_id_business AND id = p_id_staff_receiver;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff_receiver); END IF;
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, id_staff_receiver, recipient_name, note)
  VALUES (l.o_id_business, p_id_expenditure_type, p_id_currency, 1, p_amount, 0, p_payment_method, l.o_id_staff, p_id_staff_receiver,
    NULLIF(pg_catalog.btrim(p_recipient_name), ''), p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('amount', p_amount, 'id_currency', p_id_currency, 'type', p_id_expenditure_type), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) TO authenticated;
