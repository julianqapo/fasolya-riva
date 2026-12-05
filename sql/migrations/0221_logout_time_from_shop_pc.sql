-- 0221_logout_time_from_shop_pc
--
-- RUNS ON: both
-- WHAT:    fn_login_time, and update_staff dates login_valid_from with it (STAFF TOKEN RULE point 1).
-- WHY:     The shop PC signs logins with its clock corrected by the cloud's (LOCAL CLOCK RULE), but dated a password change with
--          the database's own clock. Wrong, the logout missed the old logins or ended the new ones. Example: the PC's clock a day
--          ahead, Omar's new password was refused until the next day; a day behind, the phone with his old password kept working.
-- SAFE:    A new internal function and the same update_staff with one changed date; the cloud keeps now(). A shop PC program
--          that sets no time (an older version) gets now(), as before.
-- MATCHES: sql/rpc/fn_login_time.sql, sql/rpc/update_staff.sql

-- rpc/fn_login_time.sql
CREATE FUNCTION public.fn_login_time()
RETURNS timestamptz
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN pg_catalog.current_setting('app.origin', true) = 'local'
               AND COALESCE(pg_catalog.current_setting('app.login_now', true), '') <> ''
              THEN pg_catalog.current_setting('app.login_now', true)::timestamptz
              ELSE pg_catalog.now() END
$$;
ALTER FUNCTION public.fn_login_time() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_login_time() FROM PUBLIC;

-- rpc/update_staff.sql
CREATE OR REPLACE FUNCTION public.update_staff(p_id_staff bigint, p_username text, p_password text, p_is_active boolean, p_is_deleted boolean)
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
