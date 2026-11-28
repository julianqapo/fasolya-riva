-- 0132_list_suppliers
--
-- RUNS ON: both
-- WHAT:    New list_suppliers: the Suppliers table's rows, sorted, searched by name or email, counted and paged in the
--          database, 50 a page (TABLE READ RULE). Every staff member reads names and emails; what is owed to each one,
--          how many invoices it has and the footer's total show only for the money permissions (FINANCE READ RULE), and
--          a sort by them is refused without one (NO_PERMISSION).
-- WHY:     Owner's decisions, 2026-11-27: Suppliers as designed in parked/apple-design/studio.html is a table, and every
--          table sorts by any column, loads 50 at a time and says how many are loaded of how many (CLAUDE.md STRICT
--          SCREEN RULES 18). Example: 80 suppliers sorted by what is owed on the screen alone would show the largest debt
--          of the first 50 only.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_suppliers.sql; sql/RULES.md TABLE READ RULE, FINANCE READ RULE

-- sql/rpc/list_suppliers.sql
CREATE FUNCTION public.list_suppliers(p_search text, p_sort text, p_descending boolean, p_offset integer)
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
    'due', CASE WHEN v_money THEN (SELECT COALESCE(pg_catalog.sum(due), 0) FROM shown) END,
    'money_seen', v_money)
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_suppliers(text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_suppliers(text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_suppliers(text, text, boolean, integer) TO authenticated;
