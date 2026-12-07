-- ask_debt_server(p_id_staff bigint, p_id_join_table bigint, p_amount numeric) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE, hybrid (0235): ask_debt for a tablet on a hybrid shop PC. The shop PC checks the
--            tablet's login and its take_payment on its own database first (shop-pc/server/src/cloud/debts.ts), then asks here
--            for that staff member with its own login. Nothing is written to the Log: the cloud's copy of a hybrid
--            business's Log is the shop's, read-only (SYNC LOCK GUARD); the request itself names who asked.
-- INPUTS:    the staff member the shop PC checked, the guest's seat, the amount in the base currency
-- OUTPUT:    {"id": the request}
-- TABLES:    staff, business (read); through fn_ask_debt
-- LOCKS:     the bill FOR UPDATE (fn_ask_debt)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a hybrid business (SYNC_NOT_HYBRID); the
--            staff member exists (NOT_FOUND: one added minutes ago may not have reached the cloud yet) and is active
--            (STAFF_INACTIVE); those of fn_ask_debt
-- CALLED BY: the shop PC program, for a tablet's ask_debt
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, SYNC_NOT_HYBRID, NOT_FOUND, STAFF_INACTIVE, and those of fn_ask_debt

CREATE FUNCTION public.ask_debt_server(p_id_staff bigint, p_id_join_table bigint, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s record;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  SELECT is_active, is_deleted INTO s FROM public.staff WHERE id_business = v_biz AND id = p_id_staff;
  IF NOT FOUND OR s.is_deleted THEN PERFORM public.fn_raise('NOT_FOUND', 'no such staff member on the cloud yet', 'staff', p_id_staff); END IF;
  IF NOT s.is_active THEN PERFORM public.fn_raise('STAFF_INACTIVE', 'this staff member is switched off', 'staff', p_id_staff); END IF;
  RETURN public.fn_ask_debt(v_biz, p_id_staff, p_id_join_table, p_amount);
END
$$;
ALTER FUNCTION public.ask_debt_server(bigint, bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_debt_server(bigint, bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_debt_server(bigint, bigint, numeric) TO authenticated;
