-- cancel_booking(p_id_booking bigint, p_status public.booking_status, p_note text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Marks a booking cancelled or a no-show. Refused while its deposit bill is open: staff first give the deposit
--            back or keep it as a fee and close that bill (BOOKING DEPOSIT RULE), which ends the booking by itself
--            (BOOKING ENDS WITH ITS BILL RULE, 0282); so this is for a booking with no deposit bill.
-- INPUTS:    the booking; 'cancelled' or 'no_show'; a note
-- OUTPUT:    {"id": the row}
-- TABLES:    booking (lock, update), reservation (read), log
-- LOCKS:     business lock and staff row; the booking, then its deposit bill, FOR UPDATE; the status by compare-and-set
-- CHECKS:    permission 'take_orders'; booking in this business (NOT_FOUND) and pending (BOOKING_NOT_PENDING); a valid status (INVALID_VALUE); no
--            open deposit bill (BOOKING_BILL_OPEN)
-- CALLED BY: bookings page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, BOOKING_NOT_PENDING, INVALID_VALUE, BOOKING_BILL_OPEN

CREATE FUNCTION public.cancel_booking(p_id_booking bigint, p_status public.booking_status, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  IF p_status NOT IN ('cancelled', 'no_show') THEN PERFORM public.fn_raise('INVALID_VALUE', 'cancelled or no_show', 'booking', p_id_booking); END IF;
  PERFORM 1 FROM public.booking WHERE id_business = l.o_id_business AND id = p_id_booking FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking); END IF;
  IF EXISTS (SELECT 1 FROM public.reservation WHERE id_business = l.o_id_business AND id_booking = p_id_booking AND NOT is_discharged FOR UPDATE) THEN
    PERFORM public.fn_raise('BOOKING_BILL_OPEN', 'give the deposit back or keep it as a fee, and close its bill first', 'booking', p_id_booking);
  END IF;
  UPDATE public.booking SET status = p_status, cancelled_at = pg_catalog.now(), note = COALESCE(p_note, note), id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_booking AND status = 'pending' RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'update', pg_catalog.jsonb_build_object('status', p_status, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_booking(bigint, public.booking_status, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_booking(bigint, public.booking_status, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_booking(bigint, public.booking_status, text) TO authenticated;
