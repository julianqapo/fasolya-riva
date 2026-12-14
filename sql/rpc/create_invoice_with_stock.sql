-- create_invoice_with_stock(p_request_key uuid, p_id_supplier bigint, p_id_currency bigint, p_due_date date, p_lines jsonb)
--   RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   A supplier's whole paper in one go (INVOICE LINES RULE, 0323): opens the invoice in one currency, with its due
--            day if the paper gives one, and saves every product on it (fn_receive_lines: known or new products, their
--            expiry, a barcode for the product). All or nothing: if one line is refused, there is no invoice either. Why
--            (owner, 2026-12-14): the New invoice window shows the whole paper; an invoice opened alone and filled line by
--            line was left half saved when the internet dropped on line 3 of 6.
-- INPUTS:    p_request_key; the supplier; the invoice's currency; the due day (empty = none); the lines (fn_receive_lines)
-- OUTPUT:    {"id_invoice": id, "inv_num": number, "batches": [{"id_product", "id_product_finish"}]}
-- TABLES:    supplier, currency (read), invoice (insert), log, and those of fn_receive_lines
-- LOCKS:     business lock and staff row, request_key; the rate FOR SHARE; then those of fn_receive_lines
-- CHECKS:    permission 'receive_stock'; a due day from 2000 to 2199 (INVALID_VALUE; the table holds it too); an active
--            supplier and an active currency of this business (NOT_FOUND); a rate set (RATE_MISSING); every check of
--            fn_receive_lines
-- CALLED BY: staff app, a supplier's page (the New invoice window)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, INVALID_VALUE, NOT_FOUND, RATE_MISSING, SUBSCRIPTION_EXPIRED, and
--            those of fn_receive_lines

CREATE FUNCTION public.create_invoice_with_stock(p_request_key uuid, p_id_supplier bigint, p_id_currency bigint, p_due_date date, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_num bigint; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_invoice_with_stock',
    pg_catalog.jsonb_build_object('s', p_id_supplier, 'c', p_id_currency, 'd', p_due_date, 'l', p_lines));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF p_due_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a due day from 2000 to 2199', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.supplier WHERE id_business = l.o_id_business AND id = p_id_supplier AND is_active AND NOT is_deleted;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.invoice (id_business, id_supplier, id_currency, exchange_rate, inv_num, due_date)
  VALUES (l.o_id_business, p_id_supplier, p_id_currency, public.fn_current_rate(l.o_id_business, p_id_currency), 0, p_due_date)
  RETURNING id, inv_num INTO v_id, v_num;
  PERFORM public.fn_log(l.o_id_business, 'invoice', v_id, 'insert',
    pg_catalog.jsonb_build_object('id_supplier', p_id_supplier, 'id_currency', p_id_currency, 'inv_num', v_num, 'due_date', p_due_date), l.o_id_staff, NULL);
  v_out := public.fn_receive_lines(l.o_id_business, l.o_id_staff, v_id, p_lines);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_invoice', v_id, 'inv_num', v_num, 'batches', v_out));
END
$$;
ALTER FUNCTION public.create_invoice_with_stock(uuid, bigint, bigint, date, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_invoice_with_stock(uuid, bigint, bigint, date, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_invoice_with_stock(uuid, bigint, bigint, date, jsonb) TO authenticated;
