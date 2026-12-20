-- admin_list_backups() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's backup card (owner, 2026-12-20): the copies the nightly workflow reported (admin_record_backup),
--            and whether a night was missed. "Missing" uses the same 26 hours as the alert job (fn_admin_find_alerts), so the
--            card and the alert never disagree.
--            Example: the last copy was sent 30 hours ago; the card is red, "no backup in 26 hours".
-- INPUTS:    none
-- OUTPUT:    {"rows": [{id, name, file_name, size_bytes, finished_at}] the last 30, newest first,
--            "latest_at": the newest copy's finished_at (NULL when none), "missing": no copy in the last 26 hours}
-- TABLES:    admin_backup_run (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false))
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED

CREATE FUNCTION public.admin_list_backups()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_latest timestamptz;
BEGIN
  PERFORM public.fn_admin_login(false);
  SELECT pg_catalog.max(finished_at) INTO v_latest FROM public.admin_backup_run;
  RETURN pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', r.id, 'name', r.name, 'file_name', r.file_name,
              'size_bytes', r.size_bytes, 'finished_at', r.finished_at) ORDER BY r.finished_at DESC, r.id DESC)
              FROM (SELECT * FROM public.admin_backup_run ORDER BY finished_at DESC, id DESC LIMIT 30) r), '[]'::jsonb),
    'latest_at', v_latest,
    'missing', COALESCE(v_latest < pg_catalog.now() - interval '26 hours', true));
END
$$;
ALTER FUNCTION public.admin_list_backups() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_backups() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_backups() TO authenticated;
