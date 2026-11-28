-- list_bookings(p_day text, p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Bookings table (TABLE READ RULE): the bookings of one day (today, tomorrow, or every later day), whatever
--            their status, sorted, counted and paged here, 50 a page; each with its place and its deposit bill (what was
--            paid on it, and whether it is still open: a booking is cancelled only after that bill is settled, BOOKING
--            DEPOSIT RULE); and how many people the day's waiting bookings bring. Every staff member reads them (booking's
--            read policy); changing them needs take_orders (create_booking, update_booking, cancel_booking,
--            mark_booking_arrived, open_booking_bill).
-- INPUTS:    p_day         'today', 'tomorrow' or 'later' (the day after tomorrow on), in the business's own time zone
--            p_sort        the column: 'when', 'name', 'people' or 'place'
--            p_descending  true = the latest, last letter or largest first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, id_place, place_number, booked_for, booker_name, booker_phone, people_count, status, note,
--             id_bill, deposit, bill_open}], "total": the day's bookings, "to_come": the people of its waiting bookings}
--            deposit: what was paid on the booking's bill (base currency), 0 without one
-- TABLES:    booking, place, reservation, business (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login (fn_staff_login); a known day and sort, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Bookings (shared/services/supabase/bookings.ts, page)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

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
