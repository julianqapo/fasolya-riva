-- fn_staff_admin_insert() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  An owner row (is_admin = true) can only be the first staff row of a business, the one
--           registration creates (OWNER ROW RULE).
-- KIND:     GUARD
-- ATTACHED: trg_staff_admin_insert BEFORE INSERT ON staff FOR EACH ROW WHEN (NEW.is_admin)
-- TABLES:   staff (read)
-- LOCKS:    the business lock (taken by the business's write and by the lockdown trigger)
-- ERRORS:   ADMIN_LOCKED.

CREATE FUNCTION public.fn_staff_admin_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = NEW.id_business) THEN
    PERFORM public.fn_raise('ADMIN_LOCKED', pg_catalog.format('business %s already has its owner', NEW.id_business), 'staff', NULL);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_staff_admin_insert() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_admin_insert() FROM PUBLIC;

CREATE TRIGGER trg_staff_admin_insert BEFORE INSERT ON public.staff
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.is_admin)) EXECUTE FUNCTION public.fn_staff_admin_insert();
