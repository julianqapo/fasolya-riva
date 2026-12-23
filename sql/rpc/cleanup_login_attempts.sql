-- cleanup_login_attempts() RETURNS integer
--
-- RUNS ON:   both
-- PURPOSE:   Deletes wrong-login rows older than 24 hours, and a shop PC's right logins older than 7 days (LOGIN TRY LIMIT
--            RULE point 7; on the SOFT-DELETE RULE's list). Only the last 15 minutes of wrong tries and 7 days of right logins
--            count, and an IP address is personal data, so nothing is kept longer than needed.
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
  -- a right login on the shop's network is kept 7 days: it says who uses which tablet (LOGIN TRY LIMIT RULE point 7, 0397)
  DELETE FROM public.login_attempt WHERE failed_at < pg_catalog.now() - CASE WHEN succeeded THEN interval '7 days' ELSE interval '24 hours' END;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.cleanup_login_attempts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cleanup_login_attempts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cleanup_login_attempts() TO fasolya_local_server;
