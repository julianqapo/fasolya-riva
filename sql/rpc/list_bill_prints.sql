-- list_bill_prints(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   both (used on a hybrid business's shop PC)
-- PURPOSE:   BILL PRINT RULE: the shop PC's print worker reads the bills and receipts that wait for the bills printer
--            (fn_bill_prints). A cloud-mode business's shop PC reads the same from the cloud through list_bill_prints_cloud.
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    as fn_bill_prints
-- TABLES:    those of fn_bill_prints (read)
-- LOCKS:     none: a read
-- CHECKS:    none: the program's own role, for its own business
-- CALLED BY: the local server's print worker (shop-pc/server/src/printing/print.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.list_bill_prints(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$ SELECT public.fn_bill_prints(p_id_business) $$;
ALTER FUNCTION public.list_bill_prints(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_prints(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_prints(bigint) TO fasolya_local_server;
