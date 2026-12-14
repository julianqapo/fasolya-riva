-- 0322_invoice_due_date.sql
--
-- RUNS ON:  both
-- WHAT:     A supplier invoice gets the day it is to be paid by (invoice.due_date, may be empty, from 2000 to 2199 by the
--           table: invoice_due_date_range). create_invoice takes it (p_due_date, default empty), set_invoice_due_date sets,
--           moves or clears it, and the removed-supplier guard also refuses changing it. list_supplier_invoices gives a
--           supplier's page its invoices filtered by overdue, open or paid, sorted, counted and paged, with the supplier's
--           totals (TABLE READ RULE).
-- WHY:      owner, 2026-12-14: one page per supplier, every invoice with "payment due date", overdue and paid each in their
--           own colour, a filter for overdue, not paid and paid, and every column sortable. Example: Al-Noor's invoice 214
--           for 180,000 was due on 1 December; on 14 December it shows red, "Overdue 13 days", and the Overdue filter
--           finds it among 120 invoices.
-- SAFE:     the column is new and empty, so its CHECK breaks no saved row (added NOT VALID all the same, SAFE CONSTRAINT
--           RULE). A shop PC still on the version before never sends the column, so the cloud never receives a day it
--           refuses (the reason the rule asks for two updates on a synced table cannot happen here). create_invoice keeps
--           its three inputs in place and the new one has a default, so an app on the version before still opens
--           invoices (Going back). The new functions only read or change the new column.
-- MATCHES:  sql/tables/invoice.sql, sql/triggers/fn_invoice_supplier_removed.sql, sql/rpc/create_invoice.sql,
--           sql/rpc/set_invoice_due_date.sql, sql/rpc/list_supplier_invoices.sql

ALTER TABLE public.invoice ADD COLUMN due_date date NULL;
ALTER TABLE public.invoice ADD CONSTRAINT invoice_due_date_range
  CHECK (due_date IS NULL OR due_date BETWEEN DATE '2000-01-01' AND DATE '2199-12-31') NOT VALID;

-- triggers/fn_invoice_supplier_removed.sql: the update trigger also fires when the due day changes
DROP TRIGGER trg_invoice_supplier_removed ON public.invoice;
CREATE TRIGGER trg_invoice_supplier_removed BEFORE UPDATE ON public.invoice
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND (NEW.final_total IS DISTINCT FROM OLD.final_total OR NEW.amount_paid IS DISTINCT FROM OLD.amount_paid
         OR NEW.due_date IS DISTINCT FROM OLD.due_date))
  EXECUTE FUNCTION public.fn_invoice_supplier_removed();

-- rpc/create_invoice.sql
DROP FUNCTION public.create_invoice(uuid, bigint, bigint);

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

-- rpc/set_invoice_due_date.sql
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

-- rpc/list_supplier_invoices.sql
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
