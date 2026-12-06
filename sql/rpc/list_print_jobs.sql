-- list_print_jobs(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   both (used on a hybrid business's shop PC)
-- PURPOSE:   PRINT TICKET RULE: the shop PC's print worker reads what to print next (fn_print_jobs). A cloud-mode business's
--            shop PC reads the same from the cloud through list_print_jobs_cloud.
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    as fn_print_jobs
-- TABLES:    those of fn_print_jobs (read)
-- LOCKS:     none: a read
-- CHECKS:    none: the program's own role, for its own business
-- CALLED BY: the local server's print worker (shop-pc/server/src/printing/print.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.list_print_jobs(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$ SELECT public.fn_print_jobs(p_id_business) $$;
ALTER FUNCTION public.list_print_jobs(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_print_jobs(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_print_jobs(bigint) TO fasolya_local_server;
