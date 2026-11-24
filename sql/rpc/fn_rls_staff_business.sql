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
--            ; a POS token that is stale reads nothing (STAFF TOKEN RULE)
--            ; the business is not closed (CLOSED BUSINESS RULE, 0058)
--            ; on the cloud, an owner login whose email is no longer business.email reads nothing (OWNER EMAIL CHANGE RULE)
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
     -- STAFF TOKEN RULE: a POS token from before the last login change, or without a short lifetime, reads nothing
     AND NOT public.fn_staff_token_stale(s.login_valid_from)
     -- CLOSED BUSINESS RULE: a closed business is read by nobody, also with a login issued before it closed (0058)
     AND EXISTS (SELECT 1 FROM public.business b WHERE b.id = s.id_business AND b.closed_at IS NULL)
     -- OWNER EMAIL CHANGE RULE: an owner's login with an old email reads nothing (cloud; a POS login has no email)
     AND NOT (s.is_admin AND auth.jwt() ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
              AND pg_catalog.lower(auth.jwt() ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = s.id_business))
$$;
ALTER FUNCTION public.fn_rls_staff_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_staff_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_staff_business() TO authenticated;
