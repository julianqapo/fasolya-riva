-- fn_reservation_end_booking() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  BOOKING ENDS WITH ITS BILL RULE (owner, 2026-12-10): when a booking's deposit bill closes while the booking
--           still waits for the guest (booking.status = 'pending'), the booking ends with it: booking.status = 'cancelled'
--           before booking.booked_for, 'no_show' from then on; booking.cancelled_at = now; booking.id_staff = NULL (the
--           system did it). A booking that already arrived is left alone.
--           Why: a booking can have only one bill (reservation.id_booking is unique). Closed, it can take no more deposit,
--           and the booking stayed 'pending', holding its table and time with no way to take money. Example: a booking
--           pays a 20,000 deposit, staff close its bill: booking.status stayed 'pending', and a new booking at the same
--           table and time was refused as overlapping. Now it is 'cancelled', the table is free, and staff make a new one.
--           Why the time decides: closed before the booking's time, the guest cancelled; after it, the guest did not come.
--           Held by the table, so every way a bill closes ends its booking (DATABASE IS THE GATE RULE).
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_end_booking AFTER UPDATE OF is_discharged ON reservation FOR EACH ROW, skipping sync pushes
--           (the shop PC's booking change arrives by sync on its own)
-- TABLES:   booking (update)
-- LOCKS:    the booking, by compare-and-set on status = 'pending'. It comes after the bill, against the usual order: safe,
--           since every function that closes a bill (close_bill) or changes a booking holds the business lock first, so
--           they never run at once for one business.
-- ERRORS:   none of its own; booking's guards.

CREATE FUNCTION public.fn_reservation_end_booking()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.id_booking IS NOT NULL AND NEW.is_discharged AND NOT OLD.is_discharged THEN
    UPDATE public.booking
       SET status = CASE WHEN pg_catalog.now() < booked_for THEN 'cancelled' ELSE 'no_show' END::public.booking_status,
           cancelled_at = pg_catalog.now(), id_staff = NULL, updated_at = pg_catalog.now()
     WHERE id_business = NEW.id_business AND id = NEW.id_booking AND status = 'pending';
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_end_booking() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_end_booking() FROM PUBLIC;
CREATE TRIGGER trg_reservation_end_booking AFTER UPDATE OF is_discharged ON public.reservation
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_end_booking();
