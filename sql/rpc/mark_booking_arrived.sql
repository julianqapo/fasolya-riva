-- mark_booking_arrived(p_id_booking bigint, p_id_place bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The booked guest arrived. With a deposit bill still open, it gets the place staff picked (the screen starts on
--            the booked one; another when that one cannot be used); that bill becomes the guest's bill.
-- INPUTS:    the booking; the place staff picked (or NULL for a booking with no place)
-- OUTPUT:    {"id": the row}
-- TABLES:    booking, reservation (lock, update), place (read), log
-- LOCKS:     business lock and staff row; the booking, then its deposit bill, FOR UPDATE; the one-open-bill-per-place rule
-- CHECKS:    permission 'take_orders'; booking in this business (NOT_FOUND) and pending (BOOKING_NOT_PENDING); the place usable (PLACE_UNAVAILABLE)
--            and free (PLACE_TAKEN)
-- CALLED BY: bookings page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, BOOKING_NOT_PENDING, PLACE_UNAVAILABLE, PLACE_TAKEN

CREATE FUNCTION public.mark_booking_arrived(p_id_booking bigint, p_id_place bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_bill bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  PERFORM 1 FROM public.booking WHERE id_business = l.o_id_business AND id = p_id_booking FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking); END IF;
  SELECT id INTO v_bill FROM public.reservation WHERE id_business = l.o_id_business AND id_booking = p_id_booking AND NOT is_discharged FOR UPDATE;
  UPDATE public.booking SET status = 'arrived', arrived_at = pg_catalog.now(), id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_booking AND status = 'pending' RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
  IF v_bill IS NOT NULL AND p_id_place IS NOT NULL THEN
    PERFORM 1 FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place AND NOT is_deleted AND status = 'available';
    IF NOT FOUND THEN PERFORM public.fn_raise('PLACE_UNAVAILABLE', 'this place cannot be used', 'place', p_id_place); END IF;
    IF EXISTS (SELECT 1 FROM public.reservation WHERE id_business = l.o_id_business AND id_place = p_id_place AND NOT is_discharged) THEN
      PERFORM public.fn_raise('PLACE_TAKEN', 'this place still has another open bill', 'place', p_id_place);
    END IF;
    UPDATE public.reservation SET id_place = p_id_place, updated_at = pg_catalog.now() WHERE id_business = l.o_id_business AND id = v_bill;
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'update', pg_catalog.jsonb_build_object('status', 'arrived', 'id_place', p_id_place, 'id_reservation', v_bill), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.mark_booking_arrived(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_booking_arrived(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_booking_arrived(bigint, bigint) TO authenticated;
