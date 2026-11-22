-- mark_lines_printed_cloud(p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Cloud mode with a printer server: the same step through a cloud function, because the local server is a login there (RPC
--            ONLY RULE); the business comes from the server's login.
-- INPUTS:    the parent lines the printer accepted
-- OUTPUT:    {"marked": n}
-- TABLES:    reservation_order (update)
-- LOCKS:     the business lock
-- CHECKS:    the business's active printer server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the printer server (cloud mode)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.mark_lines_printed_cloud(p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.mark_lines_printed(public.fn_server_login(), p_ids);
END
$$;
ALTER FUNCTION public.mark_lines_printed_cloud(bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_lines_printed_cloud(bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_lines_printed_cloud(bigint[]) TO authenticated;
