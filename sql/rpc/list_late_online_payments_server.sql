-- list_late_online_payments_server() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 10, hybrid (0303): list_late_online_payments for a tablet on a hybrid shop PC,
--            whose login the cloud does not know. The shop PC checks the tablet's login and its corrections permission on its
--            own database first (shop-pc/server/src/cloud/online-payments.ts), then asks here with its own login.
-- INPUTS:    none
-- OUTPUT:    see fn_late_online_payments
-- TABLES:    business (read); through fn_late_online_payments (read)
-- LOCKS:     none (a read)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a hybrid business (SYNC_NOT_HYBRID)
-- CALLED BY: the shop PC program, for a tablet's list_late_online_payments
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, SYNC_NOT_HYBRID

CREATE FUNCTION public.list_late_online_payments_server()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  RETURN public.fn_late_online_payments(v_biz);
END
$$;
ALTER FUNCTION public.list_late_online_payments_server() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_late_online_payments_server() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_late_online_payments_server() TO authenticated;
