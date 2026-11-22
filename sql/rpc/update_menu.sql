-- update_menu(p_id_menu bigint, p_name jsonb, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Renames or removes a menu section (soft delete: products and old lines still point to it).
-- INPUTS:    the section; its name; removed
-- OUTPUT:    {"id": the row}
-- TABLES:    menu (update), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE
-- CHECKS:    permission 'manage_menu'; section in this business (NOT_FOUND); a valid name (INVALID_VALUE)
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.update_menu(p_id_menu bigint, p_name jsonb, p_is_deleted boolean)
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
