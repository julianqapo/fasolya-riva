-- list_print_jobs_cloud() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   PRINT TICKET RULE in cloud mode with a shop PC: the business's active shop PC (its server login) reads what to
--            print next from the cloud (fn_print_jobs); it marks the lines with mark_lines_printed_cloud.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    as fn_print_jobs
-- TABLES:    those of fn_print_jobs (read)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the local server's print worker in cloud mode (shop-pc/server/src/printing/print.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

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
