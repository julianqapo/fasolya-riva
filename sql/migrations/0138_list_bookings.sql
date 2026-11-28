-- 0138_list_bookings
--
-- RUNS ON: both
-- WHAT:    New list_bookings: the Bookings table (one day's bookings with their place and deposit bill), sorted,
--          counted and paged in the database, 50 a page (TABLE READ RULE), and the people still to come.
-- WHY:     Owner's decisions, 2026-11-27: Bookings as designed in parked/apple-design/studio.html is a table of a day's
--          bookings; every table sorts, loads 50 at a time and says how many are loaded of how many (CLAUDE.md STRICT SCREEN
--          RULES 18). Example: a deposit paid on a booking's bill would not show beside the booking without it.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_bookings.sql; sql/RULES.md TABLE READ RULE

-- sql/rpc/list_bookings.sql
CREATE FUNCTION public.list_bookings(p_day text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_zone text; v_today date; v_from timestamptz; v_to timestamptz; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_day IS NULL OR p_day NOT IN ('today', 'tomorrow', 'later') OR p_sort IS NULL OR p_sort NOT IN ('when', 'name', 'people', 'place')
     OR p_descending IS NULL OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known day and sort, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  -- the day's bounds at midnight where the business is
  SELECT b.timezone INTO v_zone FROM public.business b WHERE b.id = l.o_id_business;
  v_today := public.fn_business_today(l.o_id_business);
  v_from := (CASE p_day WHEN 'today' THEN v_today WHEN 'tomorrow' THEN v_today + 1 ELSE v_today + 2 END)::timestamp AT TIME ZONE v_zone;
  v_to := CASE p_day WHEN 'today' THEN (v_today + 1)::timestamp AT TIME ZONE v_zone
                     WHEN 'tomorrow' THEN (v_today + 2)::timestamp AT TIME ZONE v_zone END;   -- later: no end

  WITH shown AS (
    SELECT k.id, k.id_place, p.number AS place_number, k.booked_for, k.booker_name, k.booker_phone, k.people_count, k.status, k.note,
           r.id AS id_bill, COALESCE(r.paid, 0) AS deposit, (r.id IS NOT NULL AND NOT r.is_discharged) AS bill_open
      FROM public.booking k
      LEFT JOIN public.place p ON p.id_business = k.id_business AND p.id = k.id_place
      LEFT JOIN public.reservation r ON r.id_business = k.id_business AND r.id_booking = k.id
     WHERE k.id_business = l.o_id_business AND k.booked_for >= v_from AND (v_to IS NULL OR k.booked_for < v_to)
  ), ranked AS (   -- the chosen column, then the time and id, so two pages never share or skip a row; empty values last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN COALESCE(NULLIF(booker_name, ''), booker_phone) END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN COALESCE(NULLIF(booker_name, ''), booker_phone) END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'people' THEN people_count WHEN 'place' THEN place_number END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'people' THEN people_count WHEN 'place' THEN place_number END END DESC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'when' THEN booked_for END DESC,
             booked_for, id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'id_place', id_place, 'place_number', place_number,
              'booked_for', booked_for, 'booker_name', booker_name, 'booker_phone', booker_phone, 'people_count', people_count, 'status', status,
              'note', note, 'id_bill', id_bill, 'deposit', deposit, 'bill_open', bill_open) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'to_come', (SELECT COALESCE(pg_catalog.sum(people_count), 0) FROM shown WHERE status = 'pending'))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_bookings(text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bookings(text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bookings(text, text, boolean, integer) TO authenticated;
