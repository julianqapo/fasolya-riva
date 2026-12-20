-- admin_remove_push_subscription(p_endpoint text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Turns alert notifications off on this device for the signed-in admin (hard delete, SOFT-DELETE RULE list).
-- INPUTS:    the endpoint
-- OUTPUT:    {"removed": true or false}
-- TABLES:    admin_push_subscription (delete)
-- LOCKS:     none (one statement on the admin's own row)
-- CHECKS:    an admin (fn_admin_login(false)); only their own device
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login.
--            Device state, no admin_action row.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED

CREATE FUNCTION public.admin_remove_push_subscription(p_endpoint text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(false); v_n integer;
BEGIN
  DELETE FROM public.admin_push_subscription WHERE endpoint = p_endpoint AND id_admin_user = v_me;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('removed', v_n > 0);
END
$$;
ALTER FUNCTION public.admin_remove_push_subscription(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_remove_push_subscription(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_remove_push_subscription(text) TO authenticated;
