-- 0058_closed_business_read_by_nobody
--
-- RUNS ON: both
-- WHAT:    fn_rls_staff_business and fn_rls_staff_business_with return nothing for a closed business, so every staff and owner
--          read policy shows none of its rows.
-- WHY:     CLOSED BUSINESS RULE: once closed, nobody reads the business, not only nobody logs in. Before, a login issued
--          before closing kept reading every bill, customer and invoice until it expired. Example: Riva closes her café at
--          18:00; Karim, a cashier she let go and still logged in, could download the customer list for his own café.
--          Found by the attack plan, round 2 (G9).
-- MATCHES: sql/rpc/fn_rls_staff_business.sql, fn_rls_staff_business_with.sql; sql/RULES.md CLOSED BUSINESS RULE

CREATE OR REPLACE FUNCTION public.fn_rls_staff_business()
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
     -- CLOSED BUSINESS RULE: a closed business is read by nobody, also with a login issued before it closed (0058)
     AND EXISTS (SELECT 1 FROM public.business b WHERE b.id = s.id_business AND b.closed_at IS NULL)
     -- OWNER EMAIL CHANGE RULE: an owner's login with an old email reads nothing (cloud; a POS login has no email)
     AND NOT (s.is_admin AND auth.jwt() ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
              AND pg_catalog.lower(auth.jwt() ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = s.id_business))
$$;

CREATE OR REPLACE FUNCTION public.fn_rls_staff_business_with(p_codes text[])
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
     -- CLOSED BUSINESS RULE: a closed business is read by nobody, also with a login issued before it closed (0058)
     AND EXISTS (SELECT 1 FROM public.business b WHERE b.id = s.id_business AND b.closed_at IS NULL)
     -- OWNER EMAIL CHANGE RULE: an owner's login with an old email reads nothing (cloud; a POS login has no email)
     AND NOT (s.is_admin AND auth.jwt() ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
              AND pg_catalog.lower(auth.jwt() ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = s.id_business))
     AND (s.is_admin OR EXISTS (SELECT 1 FROM public.access_permission ap JOIN public.access_list al ON al.id = ap.id_access_list
                                 WHERE ap.id_business = s.id_business AND ap.id_staff = s.id AND ap.is_active AND al.code = ANY (p_codes)))
$$;
