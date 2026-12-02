-- update_menu(p_id_menu bigint, p_name jsonb, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Renames or removes a menu section (soft delete: old lines still point to it). A section is removed only
--            when no active product is in it (SECTION EMPTY RULE, 0123): its products are moved or removed first.
-- INPUTS:    the section; its name; removed
-- OUTPUT:    {"id": the row}
-- TABLES:    menu (update), log
-- LOCKS:     business lock and staff row; the section FOR UPDATE before its products are counted (a product put in it
--            at the same second takes it FOR SHARE, trg_product_menu_guard, so one of the two waits)
-- CHECKS:    permission 'manage_menu'; section in this business (NOT_FOUND); a name of exactly the four languages, each text of at most 120 characters (INVALID_VALUE, fn_name_valid, 0193), filled in at
--            least one language (NAME_REQUIRED); removing it: no active product in it (SECTION_NOT_EMPTY). trg_menu_guard
--            holds both in the table too.
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, NAME_REQUIRED, SECTION_NOT_EMPTY

CREATE FUNCTION public.update_menu(p_id_menu bigint, p_name jsonb, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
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
