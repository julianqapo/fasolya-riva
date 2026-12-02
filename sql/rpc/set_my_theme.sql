-- set_my_theme(p_theme_id text, p_color_mode public.color_mode) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The logged-in staff member chooses their own look: light, dark or system ("Automatic"); it follows them to
--            any device.
-- INPUTS:    the mode; p_theme_id is kept only so an app of the
--            version before still works (CLAUDE.md, Going back); it is not saved (0196)
-- OUTPUT:    {"id": the row}
-- TABLES:    staff (update), log
-- LOCKS:     business lock and own staff row
-- CHECKS:    permission 'any active staff member'; a mode (INVALID_VALUE)
-- CALLED BY: the staff app, on every change of look (AccountChoices, apps/staff/app/session.tsx: authService.saveColorMode)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.set_my_theme(p_theme_id text, p_color_mode public.color_mode)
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
