-- open_booking_bill(p_id_booking bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Opens a booking's deposit bill (BOOKING DEPOSIT RULE): no place yet, so no table looks taken. The deposit is
--            then record_payment on it. A second call returns the same bill.
-- INPUTS:    the booking
-- OUTPUT:    {"id": the row}
-- TABLES:    booking (lock), reservation (insert or read), log
-- LOCKS:     business lock and staff row; the booking FOR UPDATE; the one-bill-per-booking UNIQUE rule
-- CHECKS:    permission 'take_orders'; booking in this business (NOT_FOUND) and pending (BOOKING_NOT_PENDING)
-- CALLED BY: bookings page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, BOOKING_NOT_PENDING

CREATE FUNCTION public.open_booking_bill(p_id_booking bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  SELECT pg_catalog.to_jsonb(b) INTO v_old FROM public.booking b WHERE b.id_business = l.o_id_business AND b.id = p_id_booking FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking); END IF;
  IF v_old ->> 'status' <> 'pending' THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
  INSERT INTO public.reservation (id_business, order_type, id_booking) VALUES (l.o_id_business, 'on_site', p_id_booking)
  ON CONFLICT (id_business, id_booking) WHERE id_booking IS NOT NULL DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT id INTO v_id FROM public.reservation WHERE id_business = l.o_id_business AND id_booking = p_id_booking;
    RETURN pg_catalog.jsonb_build_object('id', v_id, 'already_open', true);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', v_id, 'insert', pg_catalog.jsonb_build_object('id_booking', p_id_booking), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.open_booking_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.open_booking_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.open_booking_bill(bigint) TO authenticated;
