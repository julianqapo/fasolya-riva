-- 0056_booking_overlap_refused
--
-- RUNS ON: both
-- WHAT:    create_booking and update_booking refuse a booking that overlaps another active booking (pending or arrived) of
--          the same place, when both have an end time (BOOKING OVERLAP RULE), through the new internal
--          fn_booking_overlap_check, which locks the place first. Step 1 of the SAFE CONSTRAINT RULE: the table rule
--          (an exclusion constraint) comes in a later update, once every shop runs this one (pending-issues.md).
-- WHY:     Owner's decision, 2026-11-22. Example: a hotel booked room 12 for Mr Ali Monday to Wednesday and for Mrs Huda
--          Tuesday to Thursday, both with deposits; Mrs Huda found the room taken at check-in. Found by the attack plan,
--          round 2 (G6).
-- MATCHES: sql/rpc/fn_booking_overlap_check.sql, create_booking.sql, update_booking.sql; sql/RULES.md BOOKING OVERLAP RULE

CREATE FUNCTION public.fn_booking_overlap_check(p_id_business bigint, p_id_place bigint, p_booked_for timestamptz,
  p_departure_at timestamptz, p_except_booking bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_other record;
BEGIN
  IF p_id_place IS NULL OR p_departure_at IS NULL THEN RETURN; END IF;
  PERFORM 1 FROM public.place WHERE id_business = p_id_business AND id = p_id_place FOR UPDATE;
  SELECT id, booked_for, departure_at INTO v_other FROM public.booking
   WHERE id_business = p_id_business AND id_place = p_id_place AND status IN ('pending', 'arrived')
     AND departure_at IS NOT NULL AND id IS DISTINCT FROM p_except_booking
     AND booked_for < p_departure_at AND p_booked_for < departure_at
   ORDER BY booked_for LIMIT 1;
  IF FOUND THEN
    PERFORM public.fn_raise('BOOKING_OVERLAP', pg_catalog.format('this place is already booked from %s to %s', v_other.booked_for, v_other.departure_at),
      'booking', v_other.id);
  END IF;
END
$$;
ALTER FUNCTION public.fn_booking_overlap_check(bigint, bigint, timestamptz, timestamptz, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_booking_overlap_check(bigint, bigint, timestamptz, timestamptz, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.create_booking(p_request_key uuid, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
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

CREATE OR REPLACE FUNCTION public.update_booking(p_id_booking bigint, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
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
