-- update_booking(p_id_booking bigint, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
--   p_booker_name text, p_booker_phone text, p_departure_at timestamptz, p_note text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Changes a booking that is still pending (place, time, people, booker, departure, note).
-- INPUTS:    the booking and its new values
-- OUTPUT:    {"id": the row}
-- TABLES:    booking (update), place (read), log
-- LOCKS:     business lock and staff row; the place FOR UPDATE (fn_booking_overlap_check); the booking by compare-and-set
--            (status = 'pending')
-- CHECKS:    permission 'take_orders'; booking in this business (NOT_FOUND) and pending (BOOKING_NOT_PENDING); valid values (INVALID_VALUE); no overlap with another active booking of the place
--            that has an end time (BOOKING_OVERLAP, BOOKING OVERLAP RULE)
-- CALLED BY: bookings page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, BOOKING_NOT_PENDING, INVALID_VALUE, BOOKING_OVERLAP

CREATE FUNCTION public.update_booking(p_id_booking bigint, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
  p_booker_name text, p_booker_phone text, p_departure_at timestamptz, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  IF p_booked_for IS NULL OR (p_people_count IS NOT NULL AND p_people_count <= 0)
     OR (p_departure_at IS NOT NULL AND p_departure_at <= p_booked_for)
     OR (NULLIF(pg_catalog.btrim(p_booker_name), '') IS NULL AND NULLIF(pg_catalog.btrim(p_booker_phone), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time, a name or phone, more than 0 people, departure after arrival', 'booking', NULL);
  END IF;
  IF p_id_place IS NOT NULL THEN
    PERFORM 1 FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place AND NOT is_deleted;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'place not found', 'place', p_id_place); END IF;
  END IF;
  PERFORM public.fn_booking_overlap_check(l.o_id_business, p_id_place, p_booked_for, p_departure_at, p_id_booking);   -- BOOKING OVERLAP RULE
  UPDATE public.booking SET id_place = p_id_place, booked_for = p_booked_for, people_count = p_people_count,
         booker_name = CASE WHEN id_customer IS NULL THEN NULLIF(pg_catalog.btrim(p_booker_name), '') END,
         booker_phone = CASE WHEN id_customer IS NULL THEN NULLIF(pg_catalog.btrim(p_booker_phone), '') END,
         departure_at = p_departure_at, note = p_note, id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_booking AND status = 'pending' RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    PERFORM 1 FROM public.booking WHERE id_business = l.o_id_business AND id = p_id_booking;
    IF FOUND THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
    PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'update', pg_catalog.jsonb_build_object('id_place', p_id_place, 'booked_for', p_booked_for), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_booking(bigint, bigint, timestamptz, integer, text, text, timestamptz, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_booking(bigint, bigint, timestamptz, integer, text, text, timestamptz, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_booking(bigint, bigint, timestamptz, integer, text, text, timestamptz, text) TO authenticated;
