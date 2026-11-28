-- list_closed_bills(p_period text, p_number bigint, p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Corrections table (TABLE READ RULE): the bills closed in a period (today, 7 days, 30 days), or the one
--            bill of a number typed, sorted, counted and paged here, 50 a page. Read by those who correct them (permission
--            corrections: refund_bill, return_items, correct_transaction).
-- INPUTS:    p_period      'today', '7_days' or '30_days', counted from midnight where the business is
--            p_number      a bill's number, or NULL for every bill of the period (a number finds its bill in any period)
--            p_sort        the column: 'bill', 'closed', 'where' or 'total'
--            p_descending  true = the newest, last or largest first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, closed_at, order_type, place_number, final_total}], "total": rows matching}
--            final_total in the base currency
-- TABLES:    reservation, place, business (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with corrections (fn_staff_login: NO_PERMISSION); a known period and sort, an offset of 0 to
--            100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Corrections (shared/services/supabase/corrections.ts, page)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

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
