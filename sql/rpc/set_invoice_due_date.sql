-- set_invoice_due_date(p_id_invoice bigint, p_due_date date) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Sets, changes or clears the day a supplier invoice is to be paid by (invoice.due_date, 0322): what the
--            supplier's paper says, typed late or corrected. Why: an invoice opened in a rush has no day yet, and a
--            supplier who gives more time changes it. Example: Al-Noor agrees to wait until the 30th for invoice 214; staff
--            move its day, and it stops showing as overdue.
-- INPUTS:    the invoice; the day (empty clears it)
-- OUTPUT:    {"id_invoice": id, "due_date": the day saved}
-- TABLES:    invoice (update), supplier (read), log
-- LOCKS:     business lock and staff row; the invoice FOR UPDATE → its supplier FOR SHARE (lock order: invoice → supplier)
-- CHECKS:    permission 'receive_stock' (the one who opens invoices); the invoice is in this business (NOT_FOUND); its
--            supplier was not removed (SUPPLIER_REMOVED, REMOVED SUPPLIER RULE; the table holds it too); a day from 2000 to
--            2199 (INVALID_VALUE; the table holds it too). The same day again saves nothing and writes no Log row, so a
--            "Try again" after a lost reply is harmless without a request key.
-- CALLED BY: staff app: a supplier's page, the invoice's Due day (shared/services/supabase/suppliers.ts, setDueDate)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, NOT_FOUND, INVALID_VALUE, SUPPLIER_REMOVED

CREATE FUNCTION public.set_invoice_due_date(p_id_invoice bigint, p_due_date date)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_inv record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  IF p_due_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a due day from 2000 to 2199', NULL, NULL);
  END IF;
  SELECT id, id_supplier, due_date INTO v_inv FROM public.invoice
   WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  PERFORM 1 FROM public.supplier WHERE id_business = l.o_id_business AND id = v_inv.id_supplier AND is_deleted FOR SHARE;
  IF FOUND THEN
    PERFORM public.fn_raise('SUPPLIER_REMOVED', pg_catalog.format('supplier %s was removed; their invoices do not change', v_inv.id_supplier),
      'invoice', p_id_invoice);
  END IF;
  IF v_inv.due_date IS DISTINCT FROM p_due_date THEN
    UPDATE public.invoice SET due_date = p_due_date WHERE id_business = l.o_id_business AND id = p_id_invoice;
    PERFORM public.fn_log(l.o_id_business, 'invoice', p_id_invoice, 'update',
      pg_catalog.jsonb_build_object('due_date', pg_catalog.jsonb_build_array(v_inv.due_date, p_due_date)), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id_invoice', p_id_invoice, 'due_date', p_due_date);
END
$$;
ALTER FUNCTION public.set_invoice_due_date(bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_invoice_due_date(bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_invoice_due_date(bigint, date) TO authenticated;
