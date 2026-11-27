-- fn_product_menu_guard() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE for products (0123). (1) NAME FILLED RULE: a product's name says something in at
--           least one language (NAME_REQUIRED). (2) SECTION EMPTY RULE, its other half: an active product is never put
--           in a removed section, new or moved (SECTION_REMOVED). create_product and update_product check the same first
--           (NAME_REQUIRED; NOT_FOUND for a removed section). Why (1): a product with no name shows as an empty line on
--           the bill and the kitchen ticket, and nobody can tell what was ordered.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_product_menu_guard BEFORE INSERT OR UPDATE OF id_menu, name ON product FOR EACH ROW (skips sync pushes:
--           SYNC PUSH SESSION RULE)
-- TABLES:   menu (read), filtered by the row's own id_business
-- LOCKS:    the product's section FOR SHARE (lock order: … → product → its menu section → batch …): a section removed at
--           the same second (fn_menu_guard) either waits for this product and refuses with SECTION_NOT_EMPTY, or is
--           removed first and this product is refused
-- ERRORS:   NAME_REQUIRED, SECTION_REMOVED.

CREATE FUNCTION public.fn_product_menu_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_removed boolean;
BEGIN
  -- only a new or changed name is checked, so a product saved before 0123 with an empty name can still be removed
  IF (TG_OP = 'INSERT' OR NEW.name IS DISTINCT FROM OLD.name) AND NOT public.fn_name_filled(NEW.name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'a product needs a name in at least one language', 'product', NEW.id);
  END IF;
  IF NOT NEW.is_deleted AND (TG_OP = 'INSERT' OR NEW.id_menu IS DISTINCT FROM OLD.id_menu) THEN
    SELECT m.is_deleted INTO v_removed FROM public.menu m WHERE m.id_business = NEW.id_business AND m.id = NEW.id_menu FOR SHARE;
    IF v_removed THEN
      PERFORM public.fn_raise('SECTION_REMOVED', pg_catalog.format('menu %s is removed', NEW.id_menu), 'menu', NEW.id_menu);
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_menu_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_menu_guard() FROM PUBLIC;
CREATE TRIGGER trg_product_menu_guard BEFORE INSERT OR UPDATE OF id_menu, name ON public.product
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_product_menu_guard();
