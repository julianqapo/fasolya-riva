-- 0196_staff_theme_id_removed
--
-- RUNS ON: both
-- WHAT:    Removes staff.theme_id. The look a staff member chose is saved in color_mode only: 'light', 'dark' or
--          'system' ("Automatic", following the device). add_staff and set_my_theme no longer save a theme id; their
--          p_theme_id input stays, accepted and not saved, so an app of the version before still works.
-- WHY:     Owner, 2026-12-01: there are only three choices, light, dark and system, and color_mode holds all three.
--          Two columns for one choice could disagree. Example: theme_id 'dark' with color_mode 'light'; which one is
--          shown? This is the owner's exception to "schema changes are additive only" (CLAUDE.md section 2,
--          Database rules, rule 1).
-- SAFE:    Nothing reads staff.theme_id: the staff app never saved or read it. A shop PC still on the version before
--          sends staff rows with theme_id to the cloud; apply_sync_batch fills the row from the table's own columns
--          (jsonb_populate_record), so the extra key is ignored and the sync goes on. Until that PC updates, the
--          nightly comparison may report the staff table as different (a developer log only, nothing stops).
-- MATCHES: sql/tables/staff.sql, sql/rpc/add_staff.sql, sql/rpc/set_my_theme.sql

-- sql/rpc/add_staff.sql
CREATE OR REPLACE FUNCTION public.add_staff(p_username text, p_password text, p_theme_id text DEFAULT NULL)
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
  IF p_password IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'a password is needed', 'staff', NULL); END IF;
  PERFORM public.fn_check_password(p_password);   -- STAFF PASSWORD RULE
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND pg_catalog.lower(username) = pg_catalog.lower(v_user)) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', NULL);
  END IF;
  INSERT INTO public.staff (id_business, username, password_hash)
  VALUES (l.o_id_business, v_user, extensions.crypt(p_password, extensions.gen_salt('bf', 10))) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'insert', pg_catalog.jsonb_build_object('username', v_user), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_staff(text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_staff(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_staff(text, text, text) TO authenticated;

-- sql/rpc/set_my_theme.sql
CREATE OR REPLACE FUNCTION public.set_my_theme(p_theme_id text, p_color_mode public.color_mode)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);

  IF p_color_mode IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose light, dark or system', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.staff SET color_mode = p_color_mode WHERE id_business = l.o_id_business AND id = l.o_id_staff;
  v_id := l.o_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('color_mode', p_color_mode), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_my_theme(text, public.color_mode) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_theme(text, public.color_mode) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_theme(text, public.color_mode) TO authenticated;

ALTER TABLE public.staff DROP COLUMN theme_id;
