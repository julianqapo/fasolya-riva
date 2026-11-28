-- list_month_ends(p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Reports page's "At each month's end" table (TABLE READ RULE): the month-end snapshots, one row per month and
--            currency, sorted, counted and paged here, 50 a page. Read by the people the snapshot's read policy lets in
--            (FINANCE READ RULE: the owner and view_reports).
-- INPUTS:    p_sort        the column: 'month', 'cash', 'debt' (owed to suppliers), 'tips' or 'customer_debt'
--            p_descending  true = the newest month or the largest first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{period_month, id_currency, balance, debt, tips, customer_debt}], "total": every snapshot}
--            each amount in the row's own currency; customer_debt on the base row only (0 on the others)
-- TABLES:    monthly_business_summary_snapshot (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or view_reports (NO_PERMISSION, FINANCE READ RULE); a known sort and an offset of 0
--            to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Reports (shared/services/supabase/reports.ts, months)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_month_ends(p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  -- the same people the snapshot's read policy lets in (FINANCE READ RULE)
  IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission view_reports needed to read the month-ends', 'staff', l.o_id_staff);
  END IF;
  IF p_sort IS NULL OR p_sort NOT IN ('month', 'cash', 'debt', 'tips', 'customer_debt') OR p_descending IS NULL
     OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH shown AS (
    SELECT m.period_month, m.id_currency, m.balance, m.debt, m.tips, m.customer_debt
      FROM public.monthly_business_summary_snapshot m
     WHERE m.id_business = l.o_id_business
  ), ranked AS (   -- the chosen column, then the month and the currency, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'cash' THEN balance WHEN 'debt' THEN debt WHEN 'tips' THEN tips
               WHEN 'customer_debt' THEN customer_debt END END ASC,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'cash' THEN balance WHEN 'debt' THEN debt WHEN 'tips' THEN tips
               WHEN 'customer_debt' THEN customer_debt END END DESC,
             CASE WHEN p_descending THEN period_month END DESC, period_month, id_currency) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('period_month', period_month, 'id_currency', id_currency,
              'balance', balance, 'debt', debt, 'tips', tips, 'customer_debt', customer_debt) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_month_ends(text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_month_ends(text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_month_ends(text, boolean, integer) TO authenticated;
