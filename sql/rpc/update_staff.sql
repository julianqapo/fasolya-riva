-- update_staff(p_id_staff bigint, p_username text, p_password text, p_is_active boolean, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The owner changes a staff member's username or password (NULL keeps it), suspends or reactivates them, or
--            removes them for good. Takes effect on their next action (STAFF STILL ACTIVE RULE). A new password or
--            username, a suspension or a removal sets login_valid_from (dated by fn_login_time: on the shop PC its corrected
--            time, the one its logins carry), so every device still logged in as them must
--            log in again (STAFF TOKEN RULE). The owner's own row
--            may change its username and password but is never suspended or removed (ADMIN_LOCKED). Staff have no
--            Supabase account to change (LOCAL LOGIN RULE).
-- INPUTS:    the staff member; username; new password or NULL; active; removed
-- OUTPUT:    {"id": the row}
-- TABLES:    staff (update), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE
-- CHECKS:    owner only; staff in this business (NOT_FOUND); the owner's row is never suspended or removed (ADMIN_LOCKED, checked
--            first, 0238, and held by the trigger fn_staff_admin_update); valid username (INVALID_VALUE), a new password strong enough (WEAK_PASSWORD, STAFF PASSWORD RULE), username free
--            (USERNAME_TAKEN, capitals ignored, LOOK-ALIKE NAME RULE); a removed person is never brought back (INVALID_VALUE)
-- CALLED BY: staff page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, WEAK_PASSWORD, USERNAME_TAKEN, ADMIN_LOCKED

CREATE FUNCTION public.update_staff(p_id_staff bigint, p_username text, p_password text, p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_user text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT pg_catalog.to_jsonb(s) - 'password_hash' INTO v_old FROM public.staff s WHERE s.id_business = l.o_id_business AND s.id = p_id_staff FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff); END IF;
  -- the owner first (0238): an owner who signed up by email has no username yet, and was told "a username is 3 to 50
  -- letters" when the real cause is that the owner is never switched off (CLEAR ERRORS); the trigger still holds it
  IF (v_old ->> 'is_admin')::boolean AND (NOT COALESCE(p_is_active, true) OR COALESCE(p_is_deleted, false)) THEN
    PERFORM public.fn_raise('ADMIN_LOCKED', 'the owner is never suspended or removed', 'staff', p_id_staff);
  END IF;
  v_user := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  IF v_user !~ '^[a-z0-9._-]{3,50}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a username is 3 to 50 letters, digits, dots, dashes or underscores', 'staff', NULL);
  END IF;
  IF p_password IS NOT NULL THEN PERFORM public.fn_check_password(p_password); END IF;   -- STAFF PASSWORD RULE
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed staff member is not brought back; add them again', 'staff', p_id_staff);
  END IF;
  IF (v_old ->> 'password_hash') IS NULL AND v_old ->> 'username' IS NULL AND p_password IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new login needs a password', 'staff', p_id_staff);
  END IF;
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND pg_catalog.lower(username) = pg_catalog.lower(v_user) AND id <> p_id_staff) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', p_id_staff);
  END IF;
  UPDATE public.staff SET username = v_user,
         password_hash = CASE WHEN p_password IS NULL THEN password_hash ELSE extensions.crypt(p_password, extensions.gen_salt('bf', 10)) END,
         is_deleted = COALESCE(p_is_deleted, is_deleted),
         is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted),
         -- STAFF TOKEN RULE: a new password or username, a suspension or a removal logs out every device of this person
         login_valid_from = CASE WHEN p_password IS NOT NULL OR v_user IS DISTINCT FROM username
                                   OR (is_active AND NOT (COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted)))
                                 THEN public.fn_login_time() ELSE login_valid_from END
   WHERE id_business = l.o_id_business AND id = p_id_staff;
  v_id := p_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'username', v_user, 'password_changed', p_password IS NOT NULL, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_staff(bigint, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) TO authenticated;
