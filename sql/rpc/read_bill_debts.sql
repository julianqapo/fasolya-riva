-- read_bill_debts(p_id_reservation bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE, hybrid (0235): the shop PC reads the debt requests of one of its bills, read only,
--            when closing it on a debt the customer confirmed: its database answered DEBT_NEEDS_INTERNET, and the call runs
--            once more with this answer in app.bill_debts (rpc/fn_debt_request_read_local.sql). Replaces read_bill_joins
--            for this (kept for shop PCs on an older version).
-- INPUTS:    the bill
-- OUTPUT:    [{"id", "status", "id_customer", "name", "phone", "amount"}]; name and phone only on a confirmed request
-- TABLES:    debt_request, join_table (read)
-- LOCKS:     none (a read)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the shop PC program
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED

CREATE FUNCTION public.read_bill_debts(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'status', d.status, 'id_customer', j.id_customer,
                     'name', CASE WHEN d.status = 'confirmed' THEN d.name END, 'phone', CASE WHEN d.status = 'confirmed' THEN d.phone_number END,
                     'amount', d.amount) ORDER BY d.id)
                     FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
                    WHERE d.id_business = v_biz AND j.id_reservation = p_id_reservation), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.read_bill_debts(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.read_bill_debts(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.read_bill_debts(bigint) TO authenticated;
