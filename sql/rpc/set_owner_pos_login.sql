-- set_owner_pos_login(p_username text, p_password text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The owner sets their own POS username and password, needed before switching to hybrid (LOCAL LOGIN RULE).
-- INPUTS:    username; password
-- OUTPUT:    {"id": the row}
-- TABLES:    staff (update), log
-- LOCKS:     business lock and staff row; then those of update_staff (the owner's staff row FOR UPDATE)
-- CHECKS:    owner only; as update_staff
-- CALLED BY: settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    those of update_staff

CREATE FUNCTION public.set_owner_pos_login(p_username text, p_password text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF p_password IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'a password is needed', 'staff', l.o_id_staff); END IF;
  RETURN public.update_staff(l.o_id_staff, p_username, p_password, true, false);

END
$$;
ALTER FUNCTION public.set_owner_pos_login(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_owner_pos_login(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_owner_pos_login(text, text) TO authenticated;
