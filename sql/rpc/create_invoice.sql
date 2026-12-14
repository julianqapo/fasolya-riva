-- create_invoice(p_request_key uuid, p_id_supplier bigint, p_id_currency bigint, p_due_date date DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Opens a supplier invoice in one currency. Its number comes from fn_invoice_assign_number and its
--            rate from fn_current_rate (EXCHANGE RATE RULE); both are fixed for the invoice's life.
-- INPUTS:    p_request_key; the supplier; the invoice's currency; the day the supplier wants to be paid by (empty = none;
--            0322, with a default so an app on the version before still opens invoices: Going back)
-- OUTPUT:    {"id_invoice": id, "inv_num": number}
-- TABLES:    supplier, currency (read), invoice (insert), log
-- LOCKS:     business lock and staff row, request_key; the rate FOR SHARE
-- CHECKS:    permission 'receive_stock'; an active supplier (NOT_FOUND) and an active currency (NOT_FOUND) of this
--            business; a rate set (RATE_MISSING); a due day from 2000 to 2199 (INVALID_VALUE; the table holds it too,
--            invoice_due_date_range)
-- CALLED BY: invoices page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, INVALID_VALUE, NOT_FOUND, RATE_MISSING, SUPPLIER_REMOVED (by the table: 0259; the function answers NOT_FOUND first)

CREATE FUNCTION public.create_invoice(p_request_key uuid, p_id_supplier bigint, p_id_currency bigint, p_due_date date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_num bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_invoice',
    pg_catalog.jsonb_build_object('s', p_id_supplier, 'c', p_id_currency, 'd', p_due_date));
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
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_invoice', v_id, 'inv_num', v_num));
END
$$;
ALTER FUNCTION public.create_invoice(uuid, bigint, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_invoice(uuid, bigint, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_invoice(uuid, bigint, bigint, date) TO authenticated;
