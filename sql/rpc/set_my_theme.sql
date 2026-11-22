-- set_my_theme(p_theme_id text, p_color_mode public.color_mode) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The logged-in staff member chooses their own theme and light / dark / system mode; it follows them to any device.
-- INPUTS:    a theme id (NULL = default); the mode
-- OUTPUT:    {"id": the row}
-- TABLES:    staff (update), log
-- LOCKS:     business lock and own staff row
-- CHECKS:    permission 'any active staff member'; a mode (INVALID_VALUE); a theme id of at most 60 characters
-- CALLED BY: settings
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

  IF p_color_mode IS NULL OR pg_catalog.char_length(COALESCE(p_theme_id, '')) > 60 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a mode; a theme id has at most 60 characters', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.staff SET theme_id = p_theme_id, color_mode = p_color_mode WHERE id_business = l.o_id_business AND id = l.o_id_staff;
  v_id := l.o_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('theme_id', p_theme_id, 'color_mode', p_color_mode), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_my_theme(text, public.color_mode) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_theme(text, public.color_mode) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_theme(text, public.color_mode) TO authenticated;
