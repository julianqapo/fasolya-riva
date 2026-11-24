-- fn_rls_staff_business_with(p_codes text[]) RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   For the read policies of the money tables (FINANCE READ RULE): the login's business when the login is an
--            active staff member who is the owner or holds at least one of the given permissions, otherwise NULL, so
--            a waiter without a money permission reads none of those rows.
-- INPUTS:    the permission codes that open this table (view_reports plus the codes of the screens that work on it)
-- OUTPUT:    the business id, or NULL
-- TABLES:    staff, access_permission, access_list (read)
-- LOCKS:     none (a read that decides nothing it writes)
-- CHECKS:    the staff row of the claims exists, is active and not removed; a POS token that is stale reads
--            nothing (STAFF TOKEN RULE); the owner, or an active permission in p_codes
--            ; the business is not closed (CLOSED BUSINESS RULE, 0058)
--            ; on the cloud, an owner login whose email is no longer business.email reads nothing (OWNER EMAIL CHANGE RULE)
-- CALLED BY: the SELECT policies of business_summary, monthly_business_summary_snapshot, add_take_money, expenditure,
--            invoice, invoice_transaction, invoice_discount, business_supplier_summary
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated because policies run as the reader; it returns only the
--            caller's own business id.
-- ERRORS:    none

CREATE FUNCTION public.fn_rls_staff_business_with(p_codes text[])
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
     AND (s.is_admin OR EXISTS (SELECT 1 FROM public.access_permission ap JOIN public.access_list al ON al.id = ap.id_access_list
                                 WHERE ap.id_business = s.id_business AND ap.id_staff = s.id AND ap.is_active AND al.code = ANY (p_codes)))
$$;
ALTER FUNCTION public.fn_rls_staff_business_with(text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_staff_business_with(text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_staff_business_with(text[]) TO authenticated;
