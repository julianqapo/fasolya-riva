-- record_invoice_payment(p_request_key uuid, p_id_invoice bigint, p_type public.invoice_transaction_type, p_amount numeric,
--   p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Money between the business and a supplier on one invoice: we pay ('payment'), the supplier gives
--            money back ('refund'), or forgives the rest ('write_off', no money moves). The staff member types
--            a positive amount; a refund is saved negative. What it settles is counted in the invoice's
--            currency (INVOICE SETTLEMENT RULE).
-- INPUTS:    p_request_key; the invoice; the kind; the amount (positive); its currency; how it was paid (none for a
--            write-off); a note
-- OUTPUT:    {"id": the row}
-- TABLES:    invoice (lock), invoice_transaction (insert), log
-- LOCKS:     business lock and staff row, request_key; the invoice FOR UPDATE
-- CHECKS:    permission 'pay_suppliers'; invoice in this business (NOT_FOUND); amount > 0 (NEGATIVE_VALUE); a method
--            exactly when money moves (INVALID_VALUE); an active currency (NOT_FOUND); no overpay
--            (OVERPAY), paid never below 0 (REFUND_TOO_BIG), cash in the drawer (INSUFFICIENT_FUNDS), by trigger
-- CALLED BY: invoices page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, OVERPAY, AMOUNT_DECIMALS,
--            REFUND_TOO_BIG, INSUFFICIENT_FUNDS, RATE_MISSING, SUPPLIER_REMOVED (an invoice of a removed supplier, by the table: 0259), NUMBER_TOO_BIG (fn_check_amount)

CREATE FUNCTION public.record_invoice_payment(p_request_key uuid, p_id_invoice bigint, p_type public.invoice_transaction_type, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_supplier bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('pay_suppliers');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_invoice_payment', pg_catalog.jsonb_build_object(
    'i', p_id_invoice, 't', p_type, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'invoice', NULL);
  SELECT id_supplier INTO v_supplier FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'invoice', p_id_invoice);
  END IF;
  IF p_type IS NULL OR (p_type = 'write_off') <> (p_payment_method IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a payment or refund needs a method; a write-off has none', 'invoice', p_id_invoice);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.invoice_transaction (id_business, id_supplier, id_invoice, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, amount_in_invoice_currency, id_staff, note)
  VALUES (l.o_id_business, v_supplier, p_id_invoice, p_id_currency, 1, p_type, p_payment_method,
    CASE WHEN p_type = 'refund' THEN -p_amount ELSE p_amount END, 0, 0, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'invoice_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_invoice', p_id_invoice, 'type', p_type, 'amount', p_amount, 'id_currency', p_id_currency), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, numeric, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, numeric, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, numeric, bigint, public.payment_method, text) TO authenticated;
