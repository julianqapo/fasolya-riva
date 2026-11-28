-- fn_staff_admin_update() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  is_admin never changes, and the owner's row is never suspended or removed (OWNER ROW RULE).
-- KIND:     GUARD
-- ATTACHED: trg_staff_admin_update BEFORE UPDATE ON staff FOR EACH ROW WHEN (OLD.is_admin OR NEW.is_admin)
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   ADMIN_LOCKED.

CREATE FUNCTION public.fn_staff_admin_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.is_admin IS DISTINCT FROM OLD.is_admin
     OR NEW.is_active IS DISTINCT FROM OLD.is_active
     OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN
    PERFORM public.fn_raise('ADMIN_LOCKED', pg_catalog.format('staff %s.%s: the owner row cannot change this way', NEW.id_business, NEW.id), 'staff', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_staff_admin_update() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_admin_update() FROM PUBLIC;

CREATE TRIGGER trg_staff_admin_update BEFORE UPDATE ON public.staff
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.is_admin OR NEW.is_admin)) EXECUTE FUNCTION public.fn_staff_admin_update();
