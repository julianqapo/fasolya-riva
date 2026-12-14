-- receive_stock_lines(p_request_key uuid, p_id_invoice bigint, p_lines jsonb) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   More of a paper's products on an invoice already open, all at once (INVOICE LINES RULE, 0323): the same lines
--            as create_invoice_with_stock, through fn_receive_lines. All or nothing. Why: the Receive stock window is the
--            same list as the New invoice window (owner, 2026-12-14), so a forgotten box is added the same way, new product
--            and scanned barcode included.
-- INPUTS:    p_request_key; the invoice; the lines (fn_receive_lines)
-- OUTPUT:    {"id_invoice": id, "batches": [{"id_product", "id_product_finish"}]}
-- TABLES:    invoice (read), and those of fn_receive_lines
-- LOCKS:     business lock and staff row, request_key; then those of fn_receive_lines (the invoice is locked by the batches'
--            trigger, after the products, as receive_stock does)
-- CHECKS:    permission 'receive_stock'; an invoice of this business (NOT_FOUND); every check of fn_receive_lines; a removed
--            supplier's invoice takes nothing (SUPPLIER_REMOVED, by the table: 0259)
-- CALLED BY: staff app, a supplier's page (the Receive stock window)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, and those of fn_receive_lines

CREATE FUNCTION public.receive_stock_lines(p_request_key uuid, p_id_invoice bigint, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'receive_stock_lines',
    pg_catalog.jsonb_build_object('i', p_id_invoice, 'l', p_lines));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  v_out := public.fn_receive_lines(l.o_id_business, l.o_id_staff, p_id_invoice, p_lines);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_invoice', p_id_invoice, 'batches', v_out));
END
$$;
ALTER FUNCTION public.receive_stock_lines(uuid, bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock_lines(uuid, bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock_lines(uuid, bigint, jsonb) TO authenticated;
