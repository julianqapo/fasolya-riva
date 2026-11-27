-- fn_menu_guard() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE for menu sections (0123). (1) NAME FILLED RULE: a section's name says something in
--           at least one language (NAME_REQUIRED). (2) SECTION EMPTY RULE: a section is removed only when no active
--           product is in it (SECTION_NOT_EMPTY); its products are moved or removed first. create_menu and update_menu
--           check the same first. Why (2): a removed section that still holds Beer keeps selling it and printing its
--           orders on the Bar's printer, while the owner can no longer see or rename the section.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_menu_guard BEFORE INSERT OR UPDATE ON menu FOR EACH ROW (skips sync pushes: the shop that wrote the
--           row already checked it; SYNC PUSH SESSION RULE)
-- TABLES:   product (read), filtered by the row's own id_business
-- LOCKS:    this menu row (the UPDATE itself holds it); fn_product_menu_guard takes it FOR SHARE before putting an active
--           product in a section, so a product added at the same second waits and then sees the section removed
-- ERRORS:   NAME_REQUIRED, SECTION_NOT_EMPTY.

CREATE FUNCTION public.fn_menu_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- only a new or changed name is checked, so a section saved before 0123 with an empty name can still be removed
  IF (TG_OP = 'INSERT' OR NEW.name IS DISTINCT FROM OLD.name) AND NOT public.fn_name_filled(NEW.name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'a section needs a name in at least one language', 'menu', NEW.id);
  END IF;
  IF NEW.is_deleted AND (TG_OP = 'INSERT' OR NOT OLD.is_deleted) AND EXISTS (SELECT 1 FROM public.product p
       WHERE p.id_business = NEW.id_business AND p.id_menu = NEW.id AND NOT p.is_deleted) THEN
    PERFORM public.fn_raise('SECTION_NOT_EMPTY', pg_catalog.format('menu %s still holds products', NEW.id), 'menu', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_menu_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_menu_guard() FROM PUBLIC;
CREATE TRIGGER trg_menu_guard BEFORE INSERT OR UPDATE ON public.menu
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_menu_guard();
