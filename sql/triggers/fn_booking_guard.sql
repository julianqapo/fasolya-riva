-- fn_booking_guard() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE for bookings. (1) Only a pending booking changes: once arrived, cancelled or no-show,
--           its status, time, end time and place stay (BOOKING_NOT_PENDING). (2) A booking with an open deposit bill is
--           not cancelled or marked no-show; the bill is closed or refunded first (BOOKING_BILL_OPEN). cancel_booking,
--           update_booking and mark_booking_arrived check first.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_booking_guard BEFORE UPDATE ON booking FOR EACH ROW (skips sync pushes)
-- TABLES:   reservation (read)
-- LOCKS:    none (every booking function locks the booking first)
-- ERRORS:   BOOKING_NOT_PENDING, BOOKING_BILL_OPEN.

CREATE FUNCTION public.fn_booking_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.status <> 'pending' AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.booked_for IS DISTINCT FROM OLD.booked_for
       OR NEW.departure_at IS DISTINCT FROM OLD.departure_at OR NEW.id_place IS DISTINCT FROM OLD.id_place) THEN
    PERFORM public.fn_raise('BOOKING_NOT_PENDING', pg_catalog.format('booking %s is %s and cannot change', NEW.id, OLD.status), 'booking', NEW.id);
  END IF;
  IF NEW.status IN ('cancelled', 'no_show') AND OLD.status = 'pending' AND EXISTS (SELECT 1 FROM public.reservation r
       WHERE r.id_business = NEW.id_business AND r.id_booking = NEW.id AND NOT r.is_discharged) THEN
    PERFORM public.fn_raise('BOOKING_BILL_OPEN', pg_catalog.format('booking %s has an open deposit bill', NEW.id), 'booking', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_booking_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_booking_guard() FROM PUBLIC;
CREATE TRIGGER trg_booking_guard BEFORE UPDATE ON public.booking
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_booking_guard();
