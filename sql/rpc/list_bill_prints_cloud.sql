-- list_bill_prints_cloud() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   BILL PRINT RULE in cloud mode with a shop PC: the business's active shop PC (its server login) reads the bills
--            and receipts that wait from the cloud (fn_bill_prints); it clears each with mark_bill_printed_cloud.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    as fn_bill_prints
-- TABLES:    those of fn_bill_prints (read)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the local server's print worker in cloud mode (shop-pc/server/src/printing/print.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.list_bill_prints_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.fn_bill_prints(public.fn_server_login());
END
$$;
ALTER FUNCTION public.list_bill_prints_cloud() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_prints_cloud() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_prints_cloud() TO authenticated;
