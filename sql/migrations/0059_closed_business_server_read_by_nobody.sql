-- 0059_closed_business_server_read_by_nobody
--
-- RUNS ON: cloud
-- WHAT:    fn_rls_server_business returns nothing for a closed business, so its local server reads none of its rows either
--          (0058 does the same for staff and owners).
-- WHY:     CLOSED BUSINESS RULE: once closed, nobody reads the business, not only nobody logs in. Before, a login issued
--          before closing kept reading every bill, customer and invoice until it expired. Example: Riva closes her café at
--          18:00; Karim, a cashier she let go and still logged in, could download the customer list for his own café.
--          Found by the attack plan, round 2 (G9).
-- MATCHES: sql/rpc/fn_rls_server_business.sql; sql/RULES.md CLOSED BUSINESS RULE

CREATE OR REPLACE FUNCTION public.fn_rls_server_business()
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id_business FROM public.business_sync s
   WHERE COALESCE(auth.jwt() ->> 'login_kind', '') IN ('sync', 'server')
     AND s.id_business = NULLIF(auth.jwt() ->> 'id_business', '')::bigint
     AND s.id_local_server IS NOT NULL AND s.id_local_server::text = COALESCE(auth.jwt() ->> 'id_local_server', '')
     -- CLOSED BUSINESS RULE: a closed business is read by nobody (0059)
     AND EXISTS (SELECT 1 FROM public.business b WHERE b.id = s.id_business AND b.closed_at IS NULL)
$$;
