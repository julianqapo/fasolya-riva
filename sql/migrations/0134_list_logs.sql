-- 0134_list_logs
--
-- RUNS ON: both
-- WHAT:    New list_logs: the Change history table's rows (today, 7 days or 30 days; everyone or one person), sorted,
--          counted and paged in the database, 50 a page (TABLE READ RULE), each login reading only the rows the LOG READ
--          RULE gives it.
-- WHY:     Owner's decisions, 2026-11-27: Change history as designed in parked/apple-design/studio.html is a table, and
--          every table sorts by any column, loads 50 at a time and says how many are loaded of how many (CLAUDE.md STRICT
--          SCREEN RULES 18). Example: a month with 900 changes sorted by person on the screen alone would sort the 60 loaded.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_logs.sql; sql/RULES.md TABLE READ RULE, LOG READ RULE

-- sql/rpc/list_logs.sql
CREATE FUNCTION public.list_logs(p_period text, p_id_staff bigint, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_all boolean; v_from timestamptz; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_period IS NULL OR p_period NOT IN ('today', '7_days', '30_days') OR p_sort IS NULL OR p_sort NOT IN ('when', 'who', 'what', 'which')
     OR p_descending IS NULL OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known period and sort, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  IF p_id_staff IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND id = p_id_staff) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('staff %s not found', p_id_staff), 'staff', p_id_staff);
  END IF;
  -- the same rows the log's read policy gives this login (LOG READ RULE)
  v_all := l.o_is_admin OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports');
  -- midnight where the business is: today, or 6 or 29 days before it
  SELECT (pg_catalog.date_trunc('day', pg_catalog.now() AT TIME ZONE b.timezone)
          - pg_catalog.make_interval(days => CASE p_period WHEN 'today' THEN 0 WHEN '7_days' THEN 6 ELSE 29 END)) AT TIME ZONE b.timezone
    INTO v_from FROM public.business b WHERE b.id = l.o_id_business;

  WITH shown AS (
    SELECT g.id, g.table_name, g.record_id, g.action, g.details, g.id_staff, s.username, s.is_admin AS is_owner, g.created_at,
           COALESCE(NULLIF(s.username, ''), CASE WHEN s.is_admin THEN '' END) AS who_sort   -- the owner without a POS login sorts first
      FROM public.log g
      LEFT JOIN public.staff s ON s.id_business = g.id_business AND s.id = g.id_staff
     WHERE g.id_business = l.o_id_business AND g.created_at >= v_from
       AND (v_all OR g.id_staff = l.o_id_staff)
       AND (p_id_staff IS NULL OR g.id_staff = p_id_staff)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; the system (no person) last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'who' THEN who_sort WHEN 'what' THEN table_name::text END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'who' THEN who_sort WHEN 'what' THEN table_name::text END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'which' THEN record_id END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'which' THEN record_id END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'when' THEN created_at END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'when' THEN created_at END DESC NULLS LAST,
             CASE WHEN p_descending THEN id END DESC, id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'table_name', table_name, 'record_id', record_id,
              'action', action, 'details', details, 'id_staff', id_staff, 'username', username, 'is_owner', is_owner, 'created_at', created_at) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_logs(text, bigint, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_logs(text, bigint, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_logs(text, bigint, text, boolean, integer) TO authenticated;
