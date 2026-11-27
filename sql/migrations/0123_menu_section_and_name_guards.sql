-- 0123_menu_section_and_name_guards
--
-- RUNS ON: both
-- WHAT:    Two rules move into the tables (DATABASE IS THE GATE RULE), and the functions answer them first:
--          (1) NAME FILLED RULE: a menu section's or a product's name says something in at least one of en, ar, syr, ku
--              (NAME_REQUIRED). New fn_name_filled; create_menu, update_menu, create_product, update_product check it.
--          (2) SECTION EMPTY RULE: a section is removed only when no active product is in it (SECTION_NOT_EMPTY,
--              update_menu and trg_menu_guard), and an active product is never put in a removed section (create_product
--              and update_product: NOT_FOUND; trg_product_menu_guard: SECTION_REMOVED). update_menu now locks the section
--              FOR UPDATE before counting its products; create_product, update_product and the product guard take it FOR
--              SHARE, so a section removed and a product added at the same second never both pass.
-- WHY:     Owner's decision, 2026-11-27: "fix both on database level, and also prevent it from the code; even if the code
--          fails, the database shuts it down". Found building the Menu page. Examples: "Bar" removed while Beer is still in
--          it keeps Beer on sale and printing at the Bar's printer, with no section the owner can see; a product saved with
--          four empty names is an empty line on the bill and the kitchen ticket.
-- SAFE:    Guard triggers, not CHECKs: rows saved before 0123 are never re-checked (a section or product with an empty name
--          can still be removed; a product already in a removed section can still be changed or removed), so this update
--          cannot fail on old rows (SAFE CONSTRAINT RULE). They skip sync pushes, so a shop still on an older version never
--          has a row refused by the cloud (SYNC PUSH SESSION RULE).
-- MATCHES: sql/rpc/fn_name_filled.sql, create_menu.sql, update_menu.sql, create_product.sql, update_product.sql;
--          sql/triggers/fn_menu_guard.sql, fn_product_menu_guard.sql; sql/tables/menu.sql, product.sql;
--          sql/RULES.md NAME FILLED RULE, SECTION EMPTY RULE, LOCK BEFORE READ RULE (lock order)

-- sql/rpc/fn_name_filled.sql
CREATE FUNCTION public.fn_name_filled(p_name jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  -- any character that is not blank (a space, a tab, a new line): a name of only a tab is as empty as no name
  SELECT COALESCE((p_name ->> 'en') ~ '[^[:space:]]', false) OR COALESCE((p_name ->> 'ar') ~ '[^[:space:]]', false)
      OR COALESCE((p_name ->> 'syr') ~ '[^[:space:]]', false) OR COALESCE((p_name ->> 'ku') ~ '[^[:space:]]', false)
$$;
ALTER FUNCTION public.fn_name_filled(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_name_filled(jsonb) FROM PUBLIC;

-- sql/rpc/create_menu.sql
CREATE OR REPLACE FUNCTION public.create_menu(p_request_key uuid, p_name jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_menu', pg_catalog.jsonb_build_object('n', p_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  IF NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  INSERT INTO public.menu (id_business, name) VALUES (l.o_id_business, p_name) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'menu', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_menu(uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_menu(uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_menu(uuid, jsonb) TO authenticated;

-- sql/rpc/update_menu.sql
CREATE OR REPLACE FUNCTION public.update_menu(p_id_menu bigint, p_name jsonb, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  SELECT pg_catalog.to_jsonb(m) INTO v_old FROM public.menu m WHERE m.id_business = l.o_id_business AND m.id = p_id_menu FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  -- only a changed name is checked, so a row saved before 0123 with an empty name can still be removed
  IF p_name IS DISTINCT FROM v_old -> 'name' AND NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF COALESCE(p_is_deleted, false) AND NOT (v_old ->> 'is_deleted')::boolean AND EXISTS (SELECT 1 FROM public.product p
       WHERE p.id_business = l.o_id_business AND p.id_menu = p_id_menu AND NOT p.is_deleted) THEN
    PERFORM public.fn_raise('SECTION_NOT_EMPTY', pg_catalog.format('menu %s still holds products: move or remove them first', p_id_menu), 'menu', p_id_menu);
  END IF;
  UPDATE public.menu SET name = p_name, is_deleted = COALESCE(p_is_deleted, is_deleted) OR is_deleted,
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) OR is_deleted THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_menu RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  PERFORM public.fn_log(l.o_id_business, 'menu', v_id, 'update', pg_catalog.jsonb_build_object('name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_menu(bigint, jsonb, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_menu(bigint, jsonb, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_menu(bigint, jsonb, boolean) TO authenticated;

-- sql/rpc/create_product.sql
CREATE OR REPLACE FUNCTION public.create_product(p_request_key uuid, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_product', pg_catalog.jsonb_build_object('m', p_id_menu, 'n', p_name, 'u', p_unit, 'p', p_is_prepared));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  IF NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF p_unit IS NULL OR p_is_prepared IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a unit and whether it is made in the kitchen', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared) VALUES (l.o_id_business, p_id_menu, p_name, p_unit, p_is_prepared)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name, 'unit', p_unit, 'is_prepared', p_is_prepared), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit, boolean) TO authenticated;

-- sql/rpc/update_product.sql
CREATE OR REPLACE FUNCTION public.update_product(p_id_product bigint, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  SELECT pg_catalog.to_jsonb(p) INTO v_old FROM public.product p WHERE p.id_business = l.o_id_business AND p.id = p_id_product FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  -- only a changed name is checked, so a row saved before 0123 with an empty name can still be removed
  IF p_name IS DISTINCT FROM v_old -> 'name' AND NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed product is not brought back; add a new one', 'product', p_id_product);
  END IF;
  -- a product moves only into a section still in use (SECTION EMPTY RULE, 0123); one already in a removed section (saved
  -- before 0123) may stay there while it is changed or removed
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu
     AND (NOT is_deleted OR id = (v_old ->> 'id_menu')::bigint) FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  UPDATE public.product SET id_menu = p_id_menu, name = p_name, unit = COALESCE(p_unit, unit), is_prepared = COALESCE(p_is_prepared, is_prepared),
         is_active = COALESCE(p_is_active, is_active), is_deleted = COALESCE(p_is_deleted, is_deleted),
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_product;
  v_id := p_id_product;
  PERFORM public.fn_log(l.o_id_business, 'product', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) TO authenticated;

-- sql/triggers/fn_menu_guard.sql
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

-- sql/triggers/fn_product_menu_guard.sql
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
