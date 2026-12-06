-- list_bill_debts_server(p_id_reservation bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE, hybrid (0235): list_bill_debts for a tablet on a hybrid shop PC, whose login the
--            cloud does not know. The shop PC checks the tablet's login and its take_payment on its own database first
--            (shop-pc/server/src/cloud/debts.ts), then asks here with its own login.
-- INPUTS:    the bill
-- OUTPUT:    see fn_bill_debts
-- TABLES:    through fn_bill_debts (read)
-- LOCKS:     none (a read)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a hybrid business (SYNC_NOT_HYBRID); the
--            bill is this business's (NOT_FOUND)
-- CALLED BY: the shop PC program, for a tablet's list_bill_debts
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, SYNC_NOT_HYBRID, NOT_FOUND

CREATE FUNCTION public.list_bill_debts_server(p_id_reservation bigint)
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
  RETURN public.fn_bill_debts(v_biz, p_id_reservation);
END
$$;
ALTER FUNCTION public.list_bill_debts_server(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_debts_server(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_debts_server(bigint) TO authenticated;
