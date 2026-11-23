-- fn_rls_server_business() RETURNS bigint
--
-- RUNS ON:   cloud only
-- PURPOSE:   For read policies (RLS): the login's business when the login is that business's ACTIVE local server (sync account
--            or printer server, ONE ACTIVE SERVER RULE), otherwise NULL.
-- INPUTS:    none (reads the JWT claims)
-- OUTPUT:    the business id, or NULL
-- TABLES:    business_sync (read)
-- LOCKS:     none (a read)
-- CHECKS:    login_kind 'sync' or 'server' and the active server id
--            ; the business is not closed (CLOSED BUSINESS RULE, 0059)
-- CALLED BY: the server read policies
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated because policies run as the reader; it returns only the caller's own business id.
-- ERRORS:    none

CREATE FUNCTION public.fn_rls_server_business()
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
ALTER FUNCTION public.fn_rls_server_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_server_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_server_business() TO authenticated;
