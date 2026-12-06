-- read_bill_joins(p_id_reservation bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Hybrid DEBT FROM JOIN RULE: the local server reads which app customers joined one of its bills, read only, before it
--            puts a debt on an app customer. Replaced by read_bill_debts (DEBT CONFIRMED FIRST RULE, 0236); kept so a shop PC
--            still on an older version keeps answering until it is updated (Releases and updates, Going back).
-- INPUTS:    the bill
-- OUTPUT:    [customer ids]
-- TABLES:    join_table (read)
-- LOCKS:     none (a read)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: shop PCs on a version before 0236 (the program from 0236 on reads read_bill_debts)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED

CREATE FUNCTION public.read_bill_joins(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(DISTINCT id_customer) FROM public.join_table
                    WHERE id_business = v_biz AND id_reservation = p_id_reservation), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.read_bill_joins(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.read_bill_joins(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.read_bill_joins(bigint) TO authenticated;
