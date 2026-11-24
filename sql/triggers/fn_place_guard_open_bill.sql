-- fn_place_guard_open_bill() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE: a place with an open bill is not closed (not_available) or removed (PLACE_TAKEN).
--           update_place checks first.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_place_guard_open_bill BEFORE UPDATE OF status, is_deleted ON place FOR EACH ROW WHEN it becomes not
--           available or removed (skips sync pushes)
-- TABLES:   reservation (read)
-- LOCKS:    none (update_place locks the place first; open_bill locks the place too)
-- ERRORS:   PLACE_TAKEN.

CREATE FUNCTION public.fn_place_guard_open_bill()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = NEW.id_business AND r.id_place = NEW.id AND NOT r.is_discharged) THEN
    PERFORM public.fn_raise('PLACE_TAKEN', pg_catalog.format('place %s has an open bill', NEW.id), 'place', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_place_guard_open_bill() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_place_guard_open_bill() FROM PUBLIC;
CREATE TRIGGER trg_place_guard_open_bill BEFORE UPDATE OF status, is_deleted ON public.place
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.status = 'not_available' OR NEW.is_deleted)
                     AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted))
  EXECUTE FUNCTION public.fn_place_guard_open_bill();
