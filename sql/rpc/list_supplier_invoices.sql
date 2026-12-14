-- list_supplier_invoices(p_id_supplier bigint, p_status text, p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   A supplier's page (TABLE READ RULE): that supplier's invoices, filtered by state, sorted, counted and paged
--            here, 50 a page, with what each one still owes and whether it is late; and the supplier's totals and the count
--            of each state, for the page's summary and its filter (owner, 2026-12-14). An invoice is
--              overdue  not paid, and its due day (invoice.due_date) is before the business's today (fn_business_today);
--              open     not paid and not overdue (no due day, or the day has not passed);
--              paid     invoice.is_paid.
--            Why the database: sorting or counting only the 50 rows on screen would show the largest of those 50 as the
--            largest invoice, while a larger one waits in the next 50. Example: Al-Noor has 120 invoices; "Overdue 7" counts
--            all seven, though only two are in the first 50 by date.
-- INPUTS:    p_id_supplier  the supplier
--            p_status       'all', 'overdue', 'open' or 'paid'
--            p_sort         'number', 'date', 'due', 'status', 'total', 'paid' or 'left'
--            p_descending   true = the largest, latest or last first
--            p_offset       how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, inv_num, created_at, due_date, id_currency, total, final_total, amount_paid, left, is_paid,
--             status, days_late}], "total": rows matching the filter, "today": the business's day,
--             "counts": {all, overdue, open, paid}, "bought", "paid", "due", "overdue_due"}
--            each row in its own currency (left = final_total − amount_paid, never below 0; days_late only when overdue);
--            the totals in the base currency, over every invoice of the supplier whatever the filter: bought = Σ
--            final_total_base, paid = Σ amount_paid_base, due = business_supplier_summary.total_due_base (what the business
--            owes them, as the Suppliers table shows), overdue_due = what the overdue ones still owe. Sorted by money, an
--            invoice in dollars counts by its worth in the base currency, so two currencies sort together.
-- TABLES:    supplier, invoice, business_supplier_summary (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with a supplier money permission (FINANCE READ RULE: the owner, view_reports, receive_stock,
--            pay_suppliers, cancel_supplier_payment; NO_PERMISSION), as the invoice table's read policy; a known filter
--            and sort, an offset of 0 to 100,000 (INVALID_VALUE); a supplier of this business not removed (NOT_FOUND)
-- CALLED BY: staff app: a supplier's page (shared/services/supabase/suppliers.ts, invoicePage)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE, NOT_FOUND

CREATE FUNCTION public.list_supplier_invoices(p_id_supplier bigint, p_status text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_today date; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF NOT (public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
       OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'receive_stock')
       OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'pay_suppliers')
       OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'cancel_supplier_payment')) THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'a supplier money permission is needed to see invoices', 'staff', l.o_id_staff);
  END IF;
  IF p_status IS NULL OR p_status NOT IN ('all', 'overdue', 'open', 'paid')
     OR p_sort IS NULL OR p_sort NOT IN ('number', 'date', 'due', 'status', 'total', 'paid', 'left') OR p_descending IS NULL
     OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known filter and sort, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.supplier WHERE id_business = l.o_id_business AND id = p_id_supplier AND NOT is_deleted;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier);
  END IF;
  v_today := public.fn_business_today(l.o_id_business);

  WITH every AS (
    SELECT i.*, CASE WHEN i.is_paid THEN 'paid' WHEN i.due_date < v_today THEN 'overdue' ELSE 'open' END AS status,
           GREATEST(i.final_total - i.amount_paid, 0) AS left_cur, GREATEST(i.final_total_base - i.amount_paid_base, 0) AS left_base
      FROM public.invoice i
     WHERE i.id_business = l.o_id_business AND i.id_supplier = p_id_supplier
  ), shown AS (
    SELECT * FROM every WHERE p_status = 'all' OR status = p_status
  ), ranked AS (   -- the chosen column, then the number, so two pages never share or skip a row; an empty due day always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'date' THEN created_at WHEN 'due' THEN due_date::timestamptz END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'date' THEN created_at WHEN 'due' THEN due_date::timestamptz END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'number' THEN inv_num WHEN 'total' THEN final_total_base WHEN 'paid' THEN amount_paid_base
               WHEN 'left' THEN left_base WHEN 'status' THEN CASE status WHEN 'overdue' THEN 0 WHEN 'open' THEN 1 ELSE 2 END END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'number' THEN inv_num WHEN 'total' THEN final_total_base WHEN 'paid' THEN amount_paid_base
               WHEN 'left' THEN left_base WHEN 'status' THEN CASE status WHEN 'overdue' THEN 0 WHEN 'open' THEN 1 ELSE 2 END END END DESC NULLS LAST,
             inv_num DESC) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'inv_num', inv_num, 'created_at', created_at,
              'due_date', due_date, 'id_currency', id_currency, 'total', total, 'final_total', final_total, 'amount_paid', amount_paid,
              'left', left_cur, 'is_paid', is_paid, 'status', status,
              'days_late', CASE WHEN status = 'overdue' THEN v_today - due_date END) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'today', v_today,
    'counts', pg_catalog.jsonb_build_object('all', (SELECT pg_catalog.count(*) FROM every),
              'overdue', (SELECT pg_catalog.count(*) FROM every WHERE status = 'overdue'),
              'open', (SELECT pg_catalog.count(*) FROM every WHERE status = 'open'),
              'paid', (SELECT pg_catalog.count(*) FROM every WHERE status = 'paid')),
    'bought', (SELECT COALESCE(pg_catalog.sum(final_total_base), 0) FROM every),
    'paid', (SELECT COALESCE(pg_catalog.sum(amount_paid_base), 0) FROM every),
    'due', (SELECT COALESCE(pg_catalog.sum(b.total_due_base), 0) FROM public.business_supplier_summary b
             WHERE b.id_business = l.o_id_business AND b.id_supplier = p_id_supplier),
    'overdue_due', (SELECT COALESCE(pg_catalog.sum(left_base), 0) FROM every WHERE status = 'overdue'))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_supplier_invoices(bigint, text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_supplier_invoices(bigint, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_supplier_invoices(bigint, text, text, boolean, integer) TO authenticated;
