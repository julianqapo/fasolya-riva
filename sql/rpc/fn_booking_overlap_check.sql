-- fn_booking_overlap_check(p_id_business bigint, p_id_place bigint, p_booked_for timestamptz, p_departure_at timestamptz,
--                          p_except_booking bigint) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   BOOKING OVERLAP RULE: refuses a booking whose time overlaps another active booking (pending or arrived) of the
--            same place. Only bookings with an end time count (a hotel stay, a clinic slot); a booking without a place or
--            without an end time (a restaurant table at 19:00) is never checked. Touching ends do not overlap: one stay
--            may end at 12:00 and the next start at 12:00. The one place the overlap is written; create_booking and
--            update_booking call it.
-- INPUTS:    the business (from the caller's login), the place, the new start and end, and the booking being changed
--            (NULL for a new one), which is left out of the check
-- OUTPUT:    nothing; raises BOOKING_OVERLAP
-- TABLES:    place (lock), booking (read)
-- LOCKS:     the place row FOR UPDATE (LOCK BEFORE READ): every booking writer of that place locks it first, so two
--            receptionists booking room 12 at the same second check one after the other
-- CHECKS:    no active booking of this place in this business overlaps [p_booked_for, p_departure_at)
-- CALLED BY: create_booking, update_booking
-- ACCESS:    internal, never granted to logins (RPC ONLY RULE). SET search_path = ''.
-- ERRORS:    BOOKING_OVERLAP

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
