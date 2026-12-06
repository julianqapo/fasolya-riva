-- remove_debt_request_server(p_id_debt_request bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE, hybrid (0235): remove_debt_request for a tablet on a hybrid shop PC. The shop PC
--            checks the tablet's login and its take_payment on its own database first (shop-pc/server/src/cloud/debts.ts). The
--            bill's state here is the cloud's copy: a bill the shop PC closed with this request a moment ago, not synced
--            yet, still looks open; the request is then marked 'used' when the closed bill arrives (fn_discharge_join_tables),
--            because the customer had confirmed it. Nothing is written to the Log (the cloud's copy is read-only).
-- INPUTS:    the request
-- OUTPUT:    {"id", "status": "removed"}
-- TABLES:    business (read); through fn_remove_debt_request
-- LOCKS:     the bill, then the request, FOR UPDATE (fn_remove_debt_request)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a hybrid business (SYNC_NOT_HYBRID); those
--            of fn_remove_debt_request
-- CALLED BY: the shop PC program, for a tablet's remove_debt_request
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, SYNC_NOT_HYBRID, and those of fn_remove_debt_request

CREATE FUNCTION public.remove_debt_request_server(p_id_debt_request bigint)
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
  RETURN public.fn_remove_debt_request(v_biz, p_id_debt_request);
END
$$;
ALTER FUNCTION public.remove_debt_request_server(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_debt_request_server(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_debt_request_server(bigint) TO authenticated;
