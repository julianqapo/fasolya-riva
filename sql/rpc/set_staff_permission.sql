-- set_staff_permission(p_id_staff bigint, p_id_access_list bigint, p_is_active boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Gives (true) or takes away (false) one permission of a staff member, under the GRANT LIMIT RULE: the caller
--            needs 'grant_permissions' and may give or take away only permissions they hold themselves (the owner
--            holds all); never on the owner's row. The row is kept and switched, so the history stays.
-- INPUTS:    the staff member; the permission; on or off
-- OUTPUT:    {"id": the row}
-- TABLES:    staff, access_list (read), access_permission (upsert), log
-- LOCKS:     business lock and staff row; the target staff row FOR UPDATE; the UNIQUE (staff, permission) rule
-- CHECKS:    permission 'grant_permissions'; staff in this business (NOT_FOUND), not the owner (ADMIN_LOCKED); a known permission (NOT_FOUND); the caller
--            holds it (PERMISSION_NOT_HELD)
-- CALLED BY: permissions page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ADMIN_LOCKED, PERMISSION_NOT_HELD

CREATE FUNCTION public.set_staff_permission(p_id_staff bigint, p_id_access_list bigint, p_is_active boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_admin boolean; v_code text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('grant_permissions');

  SELECT s.is_admin INTO v_admin FROM public.staff s WHERE s.id_business = l.o_id_business AND s.id = p_id_staff FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff); END IF;
  IF v_admin THEN PERFORM public.fn_raise('ADMIN_LOCKED', 'the owner holds every permission', 'staff', p_id_staff); END IF;
  SELECT code INTO v_code FROM public.access_list WHERE id = p_id_access_list;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'permission not found', 'access_list', p_id_access_list); END IF;
  IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, v_code) THEN
    PERFORM public.fn_raise('PERMISSION_NOT_HELD', pg_catalog.format('you do not hold %s, so you cannot give or take it', v_code), 'access_list', p_id_access_list);
  END IF;
  INSERT INTO public.access_permission (id_business, id_staff, id_access_list, is_active)
  VALUES (l.o_id_business, p_id_staff, p_id_access_list, COALESCE(p_is_active, false))
  ON CONFLICT (id_business, id_staff, id_access_list) DO UPDATE SET is_active = EXCLUDED.is_active, updated_at = pg_catalog.now()
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'access_permission', v_id, 'update', pg_catalog.jsonb_build_object('id_staff', p_id_staff, 'permission', v_code, 'is_active', p_is_active), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_staff_permission(bigint, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_staff_permission(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_staff_permission(bigint, bigint, boolean) TO authenticated;
