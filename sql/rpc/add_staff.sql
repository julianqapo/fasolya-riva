-- add_staff(p_username text, p_password text, p_theme_id text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The owner adds a staff member with a POS login (slug + username + password). The password is stored only
--            as a bcrypt hash; the server checks it at login (LOCAL LOGIN RULE: staff have no Supabase account).
--            Never takes is_admin (OWNER ROW RULE).
-- INPUTS:    the username (lower-cased), the password (4 characters or more), an optional theme
-- OUTPUT:    {"id": the row}
-- TABLES:    staff (insert), log
-- LOCKS:     business lock and staff row; the UNIQUE username rule
-- CHECKS:    owner only; a valid username (INVALID_VALUE) not used in this business, capitals ignored (USERNAME_TAKEN,
--            LOOK-ALIKE NAME RULE); a password (INVALID_VALUE)
-- CALLED BY: staff page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE, USERNAME_TAKEN

CREATE FUNCTION public.add_staff(p_username text, p_password text, p_theme_id text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_user text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  v_user := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  IF v_user !~ '^[a-z0-9._-]{3,50}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a username is 3 to 50 letters, digits, dots, dashes or underscores', 'staff', NULL);
  END IF;
  IF p_password IS NOT NULL AND pg_catalog.char_length(p_password) < 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a password has at least 4 characters', 'staff', NULL);
  END IF;
  IF p_password IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'a password is needed', 'staff', NULL); END IF;
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND pg_catalog.lower(username) = pg_catalog.lower(v_user)) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', NULL);
  END IF;
  INSERT INTO public.staff (id_business, username, password_hash, theme_id)
  VALUES (l.o_id_business, v_user, extensions.crypt(p_password, extensions.gen_salt('bf', 10)), p_theme_id) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'insert', pg_catalog.jsonb_build_object('username', v_user), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_staff(text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_staff(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_staff(text, text, text) TO authenticated;
