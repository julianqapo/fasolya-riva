-- 0358_owed_suppliers_never_below_zero
--
-- RUNS ON: both
-- WHAT:    what is owed to suppliers in all (read_owed's "due" on the Dashboard, list_suppliers' "due" under the Suppliers
--          table) adds each supplier's own total, a supplier who owes the business counting 0; within one supplier the money
--          still nets (what they owe back on one invoice comes off what is owed on another).
-- WHY:     a supplier who owes the business was taken off what is owed to the others, so the total was too low and could be
--          less than the overdue amount beside it. Example: Fresh Farms business_supplier_summary.total_due_base 100,000,
--          Baghdad Drinks -30,000 (paid twice): the Dashboard said 70,000 owed and 100,000 overdue, and the owner paid Fresh
--          Farms 70,000 while 100,000 was due. Each row of the Suppliers table already showed "—" for such a supplier.
-- SAFE:    replaces two functions that only read; their inputs and outputs keep their shape; nothing saved changes.
-- MATCHES: sql/rpc/read_owed.sql, sql/rpc/list_suppliers.sql
-- TESTS:   sql_test/attack/112_owed.sql (OW05)

-- rpc/read_owed.sql
CREATE OR REPLACE FUNCTION public.read_owed()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_today date; v_suppliers jsonb; v_customers jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'receive_stock')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'pay_suppliers')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'cancel_supplier_payment') THEN
    v_today := public.fn_business_today(l.o_id_business);   -- the business's own day (TIME RULE)
    SELECT pg_catalog.jsonb_build_object(
      'due', (SELECT COALESCE(pg_catalog.sum(GREATEST(o.due, 0)), 0) FROM (   -- each supplier's own total, never below 0 (0358)
                SELECT pg_catalog.sum(b.total_due_base) AS due FROM public.business_supplier_summary b
                  JOIN public.supplier s ON s.id_business = b.id_business AND s.id = b.id_supplier AND NOT s.is_deleted
                 WHERE b.id_business = l.o_id_business GROUP BY b.id_supplier) o),
      'overdue_due', COALESCE(pg_catalog.sum(GREATEST(i.final_total_base - i.amount_paid_base, 0)), 0), 'overdue', pg_catalog.count(*))
      INTO v_suppliers
      FROM public.invoice i
      JOIN public.supplier s ON s.id_business = i.id_business AND s.id = i.id_supplier AND NOT s.is_deleted
     WHERE i.id_business = l.o_id_business AND NOT i.is_paid AND i.due_date < v_today;
  END IF;
  IF public.fn_has_permission(l.o_id_business, l.o_id_staff, 'take_payment')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'manage_customers')
     OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections') THEN
    WITH owing AS (
      SELECT c.id, c.debt FROM public.business_customer c
       WHERE c.id_business = l.o_id_business AND NOT c.is_deleted AND c.debt > 0
    ), bill AS (   -- only the bills of those who owe: each customer's part still owed on it (BILL DEBT RULE, as fn_bill_open_debt)
      SELECT t.id_reservation
        FROM owing o
        JOIN public.reservation_transaction t ON t.id_business = l.o_id_business AND t.id_business_customer = o.id
         AND t.type IN ('debt', 'debt_payment', 'debt_write_off')
       GROUP BY t.id_reservation, t.id_business_customer
      HAVING pg_catalog.sum(CASE WHEN t.type = 'debt' THEN t.amount_in_base_currency ELSE -t.amount_in_base_currency END) > 0
    )
    SELECT pg_catalog.jsonb_build_object('owed', (SELECT COALESCE(pg_catalog.sum(debt), 0) FROM owing),
             'customers', (SELECT pg_catalog.count(*) FROM owing), 'bills', (SELECT pg_catalog.count(DISTINCT id_reservation) FROM bill))
      INTO v_customers;
  END IF;
  RETURN pg_catalog.jsonb_build_object('suppliers', v_suppliers, 'customers', v_customers);
END
$$;

-- rpc/list_suppliers.sql
CREATE OR REPLACE FUNCTION public.list_suppliers(p_search text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_money boolean; v_pat text; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_sort IS NULL OR p_sort NOT IN ('name', 'email', 'invoices', 'due') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort, a search of at most 100 characters, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  -- the same people the invoice and business_supplier_summary read policies let in (FINANCE READ RULE)
  v_money := public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'receive_stock')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'pay_suppliers')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'cancel_supplier_payment');
  IF p_sort IN ('invoices', 'due') AND NOT v_money THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'a supplier money permission is needed to sort by invoices or what is owed', 'staff', l.o_id_staff);
  END IF;
  -- the typed text matches anywhere in the name or the email; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH shown AS (
    SELECT s.id, s.name, s.email, s.is_active,
           CASE WHEN v_money THEN (SELECT pg_catalog.count(*) FROM public.invoice i WHERE i.id_business = s.id_business AND i.id_supplier = s.id) END AS invoices,
           CASE WHEN v_money THEN (SELECT COALESCE(pg_catalog.sum(b.total_due_base), 0) FROM public.business_supplier_summary b
                                    WHERE b.id_business = s.id_business AND b.id_supplier = s.id) END AS due
      FROM public.supplier s
     WHERE s.id_business = l.o_id_business AND NOT s.is_deleted
       AND (v_pat IS NULL OR s.name ILIKE v_pat OR s.email ILIKE v_pat)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'name' THEN name WHEN 'email' THEN NULLIF(email, '') END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'name' THEN name WHEN 'email' THEN NULLIF(email, '') END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'invoices' THEN invoices WHEN 'due' THEN due END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'invoices' THEN invoices WHEN 'due' THEN due END END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'email', email, 'is_active', is_active,
              'invoices', invoices, 'due', due) ORDER BY n) FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'due', CASE WHEN v_money THEN (SELECT COALESCE(pg_catalog.sum(GREATEST(due, 0)), 0) FROM shown) END,
    'money_seen', v_money)
  INTO v_out;
  RETURN v_out;
END
$$;
