-- mark_bill_printed_cloud(p_id_reservation bigint, p_since timestamptz) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   BILL PRINT RULE in cloud mode with a shop PC: mark_bill_printed through a cloud function, because the shop PC is a
--            login there (RPC ONLY RULE); the business comes from the server's login.
-- INPUTS:    the bill; the time it waited since, as fn_bill_prints gave it
-- OUTPUT:    {"marked": 0 or 1}
-- TABLES:    reservation (update)
-- LOCKS:     the business lock
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the local server's print worker in cloud mode
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.mark_bill_printed_cloud(p_id_reservation bigint, p_since timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.mark_bill_printed(public.fn_server_login(), p_id_reservation, p_since);
END
$$;
ALTER FUNCTION public.mark_bill_printed_cloud(bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_bill_printed_cloud(bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_bill_printed_cloud(bigint, timestamptz) TO authenticated;
