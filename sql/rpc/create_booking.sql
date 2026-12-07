-- create_booking(p_request_key uuid, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
--   p_booker_name text, p_booker_phone text, p_departure_at timestamptz DEFAULT NULL, p_note text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Staff book a future visit (a calendar entry; it holds no money: a deposit goes on its bill, BOOKING DEPOSIT RULE).
-- INPUTS:    p_request_key; the place or NULL; when; how many; the booker's name and / or phone; departure (hotels); a note
-- OUTPUT:    {"id": the row}
-- TABLES:    place (read), booking (insert), log
-- LOCKS:     business lock and staff row, request_key; the place FOR UPDATE (fn_booking_overlap_check); the new
--            booking needs no lock
-- CHECKS:    permission 'take_orders'; valid time, people and booker (INVALID_VALUE); a place of this business (NOT_FOUND); no overlap with another active booking of the place
--            that has an end time (BOOKING_OVERLAP, BOOKING OVERLAP RULE)
-- CALLED BY: bookings page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, REQUEST_KEY_*, BOOKING_OVERLAP

CREATE FUNCTION public.create_booking(p_request_key uuid, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
  p_booker_name text, p_booker_phone text, p_departure_at timestamptz DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_booking', pg_catalog.jsonb_build_object('p', p_id_place, 'f', p_booked_for, 'c', p_people_count, 'n', p_booker_name, 'ph', p_booker_phone, 'd', p_departure_at));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF p_booked_for IS NULL OR (p_people_count IS NOT NULL AND p_people_count <= 0)
     OR (p_departure_at IS NOT NULL AND p_departure_at <= p_booked_for)
     OR (NULLIF(pg_catalog.btrim(p_booker_name), '') IS NULL AND NULLIF(pg_catalog.btrim(p_booker_phone), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time, a name or phone, more than 0 people, departure after arrival', 'booking', NULL);
  END IF;
  IF p_id_place IS NOT NULL THEN
    PERFORM 1 FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place AND NOT is_deleted;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'place not found', 'place', p_id_place); END IF;
  END IF;
  PERFORM public.fn_booking_overlap_check(l.o_id_business, p_id_place, p_booked_for, p_departure_at, NULL);   -- BOOKING OVERLAP RULE
  INSERT INTO public.booking (id_business, id_place, booker_name, booker_phone, booked_for, people_count, departure_at, id_staff, note)
  VALUES (l.o_id_business, p_id_place, NULLIF(pg_catalog.btrim(p_booker_name), ''), NULLIF(pg_catalog.btrim(p_booker_phone), ''), p_booked_for,
    p_people_count, p_departure_at, l.o_id_staff, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'insert', pg_catalog.jsonb_build_object('id_place', p_id_place, 'booked_for', p_booked_for), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_booking(uuid, bigint, timestamptz, integer, text, text, timestamptz, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_booking(uuid, bigint, timestamptz, integer, text, text, timestamptz, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_booking(uuid, bigint, timestamptz, integer, text, text, timestamptz, text) TO authenticated;
