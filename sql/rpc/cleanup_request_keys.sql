-- cleanup_request_keys() RETURNS integer
--
-- RUNS ON:   both
-- PURPOSE:   Deletes request keys older than 2 days (REQUEST KEY RULE; on the SOFT-DELETE RULE's list).
-- INPUTS:    none
-- OUTPUT:    how many were deleted
-- TABLES:    request_key (delete)
-- LOCKS:     none (old rows nobody uses)
-- CHECKS:    none
-- CALLED BY: run_daily_jobs
-- ACCESS:    internal (called by run_daily_jobs as the database owner; never granted). SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.cleanup_request_keys()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  DELETE FROM public.request_key WHERE created_at < pg_catalog.now() - interval '2 days';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.cleanup_request_keys() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cleanup_request_keys() FROM PUBLIC;
