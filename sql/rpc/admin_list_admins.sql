-- admin_list_admins() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's list of admins: who may sign in, who is switched off, who never signed in yet.
-- INPUTS:    none
-- OUTPUT:    [{"id", "email", "created_at", "disabled_at", "signed_in": a login is linked, "me": the caller}], by email
-- TABLES:    admin_user (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false))
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. Never the login ids.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED

CREATE FUNCTION public.admin_list_admins()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(false);
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', a.id, 'email', a.email, 'created_at', a.created_at,
            'disabled_at', a.disabled_at, 'signed_in', a.id_auth_user IS NOT NULL, 'me', a.id = v_me) ORDER BY a.email)
     FROM public.admin_user a), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_list_admins() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_admins() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_admins() TO authenticated;
