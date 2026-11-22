-- fn_rls_staff_business() RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   For read policies (RLS): the login's business when the login is a staff member or owner who is
--            still active and not removed, otherwise NULL, so a removed staff member reads nothing (STAFF
--            STILL ACTIVE RULE, RLS section).
-- INPUTS:    none (reads the JWT claims)
-- OUTPUT:    the business id, or NULL
-- TABLES:    staff (read)
-- LOCKS:     none (a read that decides nothing it writes)
-- CHECKS:    the staff row of the claims exists, is active and not removed
-- CALLED BY: every staff SELECT policy
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated because policies run as the reader; it returns only the
--            caller's own business id.
-- ERRORS:    none

CREATE FUNCTION public.fn_rls_staff_business()
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id_business FROM public.staff s
   WHERE s.id_business = NULLIF(auth.jwt() ->> 'id_business', '')::bigint
     AND s.id = NULLIF(auth.jwt() ->> 'id_staff', '')::bigint
     AND s.is_active AND NOT s.is_deleted
$$;
ALTER FUNCTION public.fn_rls_staff_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_staff_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_staff_business() TO authenticated;
