-- 0282_booking_ends_with_its_bill
--
-- RUNS ON: both
-- WHAT:    A new trigger, trg_reservation_end_booking: when a booking's deposit bill closes (reservation.is_discharged
--          becomes true) while the booking is still 'pending', the booking ends: 'cancelled' before booking.booked_for,
--          'no_show' from then on (BOOKING ENDS WITH ITS BILL RULE). Then it ends the bookings already left 'pending' with
--          a closed deposit bill, the same way.
-- WHY:     A booking can have only one bill. Once it closed, the booking stayed 'pending', held its table and time, and
--          could take no deposit again. Example: a 20,000 deposit, the bill closed: a new booking at the same table and
--          time was refused as overlapping.
-- SAFE:    Only bookings still 'pending' whose deposit bill is closed change. The repair skips a booking whose business
--          refuses the write here (the cloud copy of a hybrid business: the shop PC repairs it and syncs it; a closed or
--          switching business), so the migration never fails on old rows.
-- MATCHES: sql/triggers/fn_reservation_end_booking.sql; sql/tables/reservation.sql, sql/tables/booking.sql (headers);
--          sql/RULES.md BOOKING DEPOSIT RULE, BOOKING ENDS WITH ITS BILL RULE

-- triggers/fn_reservation_end_booking.sql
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

-- the bookings already left 'pending' with a closed deposit bill, one at a time: a business that refuses the write here
-- is skipped, never the whole migration
DO $$
DECLARE b record;
BEGIN
  FOR b IN SELECT k.id_business, k.id FROM public.booking k
            WHERE k.status = 'pending'
              AND EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = k.id_business AND r.id_booking = k.id AND r.is_discharged)
  LOOP
    BEGIN
      UPDATE public.booking
         SET status = CASE WHEN pg_catalog.now() < booked_for THEN 'cancelled' ELSE 'no_show' END::public.booking_status,
             cancelled_at = pg_catalog.now(), id_staff = NULL, updated_at = pg_catalog.now()
       WHERE id_business = b.id_business AND id = b.id AND status = 'pending';
    EXCEPTION WHEN check_violation THEN NULL;   -- fn_raise: the business refuses the write here
    END;
  END LOOP;
END
$$;
