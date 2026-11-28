-- 0139_list_closed_bills
--
-- RUNS ON: both
-- WHAT:    New list_closed_bills: the Corrections table (the bills closed in a period, or the bill of a number
--          typed), sorted, counted and paged in the database, 50 a page (TABLE READ RULE), for the corrections permission.
-- WHY:     Owner's decisions, 2026-11-27: Corrections as designed in parked/apple-design/studio.html is a table of closed
--          bills to fix; every table sorts, loads 50 at a time and says how many are loaded of how many (CLAUDE.md STRICT
--          SCREEN RULES 18). Example: a wrong payment on yesterday's bill 5109 could not be found from any screen.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_closed_bills.sql; sql/RULES.md TABLE READ RULE

-- sql/rpc/list_closed_bills.sql
CREATE FUNCTION public.list_closed_bills(p_period text, p_number bigint, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_from timestamptz; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  IF p_period IS NULL OR p_period NOT IN ('today', '7_days', '30_days') OR p_sort IS NULL OR p_sort NOT IN ('bill', 'closed', 'where', 'total')
     OR p_descending IS NULL OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known period and sort, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  SELECT (pg_catalog.date_trunc('day', pg_catalog.now() AT TIME ZONE b.timezone)
          - pg_catalog.make_interval(days => CASE p_period WHEN 'today' THEN 0 WHEN '7_days' THEN 6 ELSE 29 END)) AT TIME ZONE b.timezone
    INTO v_from FROM public.business b WHERE b.id = l.o_id_business;

  WITH shown AS (
    SELECT r.id, COALESCE(r.discharged_at, r.updated_at) AS closed_at, r.order_type, p.number AS place_number, r.final_total
      FROM public.reservation r
      LEFT JOIN public.place p ON p.id_business = r.id_business AND p.id = r.id_place
     WHERE r.id_business = l.o_id_business AND r.is_discharged
       AND (CASE WHEN p_number IS NULL THEN COALESCE(r.discharged_at, r.updated_at) >= v_from ELSE r.id = p_number END)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'where' THEN COALESCE(place_number, 0) WHEN 'total' THEN final_total END END ASC,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'where' THEN COALESCE(place_number, 0) WHEN 'total' THEN final_total END END DESC,
             CASE WHEN NOT p_descending AND p_sort = 'closed' THEN closed_at END ASC,
             CASE WHEN p_descending AND p_sort = 'closed' THEN closed_at END DESC,
             CASE WHEN p_descending THEN id END DESC, id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'closed_at', closed_at, 'order_type', order_type,
              'place_number', place_number, 'final_total', final_total) ORDER BY n) FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_closed_bills(text, bigint, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_closed_bills(text, bigint, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_closed_bills(text, bigint, text, boolean, integer) TO authenticated;
