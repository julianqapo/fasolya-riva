-- 0178_print_jobs_cloud
--
-- RUNS ON: cloud
-- WHAT:    list_print_jobs_cloud: a cloud-mode business's shop PC reads what to print next from the cloud.
-- WHY:     In cloud mode the bills are on the cloud, and the shop PC only prints them (CLAUDE.md section 2: a local server
--          is optional, only needed to use printers).
-- MATCHES: sql/rpc/list_print_jobs_cloud.sql
CREATE FUNCTION public.list_print_jobs_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.fn_print_jobs(public.fn_server_login());
END
$$;
ALTER FUNCTION public.list_print_jobs_cloud() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_print_jobs_cloud() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_print_jobs_cloud() TO authenticated;
