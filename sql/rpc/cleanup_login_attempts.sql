-- cleanup_login_attempts() RETURNS integer
--
-- RUNS ON:   both
-- PURPOSE:   Deletes wrong-login rows older than 24 hours (LOGIN TRY LIMIT RULE; on the SOFT-DELETE RULE's list). Only
--            the last 15 minutes count, and an IP address is personal data, so nothing is kept longer than needed.
-- INPUTS:    none
-- OUTPUT:    how many were deleted
-- TABLES:    login_attempt (delete)
-- LOCKS:     none (old rows nobody counts any more)
-- CHECKS:    none
-- CALLED BY: run_daily_jobs
-- ACCESS:    internal, never granted to logins. SET search_path = ''. Granted to fasolya_local_server.
-- ERRORS:    none

CREATE FUNCTION public.cleanup_login_attempts()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  DELETE FROM public.login_attempt WHERE failed_at < pg_catalog.now() - interval '24 hours';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.cleanup_login_attempts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cleanup_login_attempts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cleanup_login_attempts() TO fasolya_local_server;
