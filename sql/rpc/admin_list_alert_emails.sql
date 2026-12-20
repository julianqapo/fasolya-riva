-- admin_list_alert_emails() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The addresses that get the alert emails now (admin_alert_email not removed), for the admin app's settings.
-- INPUTS:    none
-- OUTPUT:    [{"id", "email", "added_at", "added_by": the admin's email}], by email
-- TABLES:    admin_alert_email, admin_user (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false))
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED

CREATE FUNCTION public.admin_list_alert_emails()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_admin_login(false);
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'email', e.email, 'added_at', e.added_at,
            'added_by', a.email) ORDER BY e.email)
     FROM public.admin_alert_email e JOIN public.admin_user a ON a.id = e.id_admin_user_added
    WHERE e.removed_at IS NULL), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_list_alert_emails() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_alert_emails() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_alert_emails() TO authenticated;
