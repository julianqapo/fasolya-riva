-- fn_reservation_place_available() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE: an open bill sits only on a place that exists, is available and is not removed
--           (PLACE_UNAVAILABLE). open_bill and mark_booking_arrived check first.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_place_available BEFORE INSERT OR UPDATE OF id_place ON reservation FOR EACH ROW WHEN the bill
--           has a place and is open (skips sync pushes)
-- TABLES:   place (read)
-- LOCKS:    none (open_bill and mark_booking_arrived lock the place first)
-- ERRORS:   PLACE_UNAVAILABLE.

CREATE FUNCTION public.fn_reservation_place_available()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.place p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_place
                   AND p.status = 'available' AND NOT p.is_deleted) THEN
    PERFORM public.fn_raise('PLACE_UNAVAILABLE', pg_catalog.format('place %s is not available', NEW.id_place), 'place', NEW.id_place);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_place_available() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_place_available() FROM PUBLIC;
CREATE TRIGGER trg_reservation_place_available BEFORE INSERT OR UPDATE OF id_place ON public.reservation
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.id_place IS NOT NULL AND NOT NEW.is_discharged)
  EXECUTE FUNCTION public.fn_reservation_place_available();
