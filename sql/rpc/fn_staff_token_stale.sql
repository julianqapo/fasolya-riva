-- fn_staff_token_stale(p_login_valid_from timestamptz) RETURNS boolean
--
-- RUNS ON:   both
-- PURPOSE:   STAFF TOKEN RULE: true when the login's POS token (a staff or owner token signed by a login server, which
--            carries no email) must be refused: it has no issue time (iat) or expiry (exp), it lasts more than 12 hours,
--            or it was issued before the staff member's login_valid_from (the password or username changed, or the
--            member was suspended or removed, after it was issued). The owner's email login (Supabase Auth, it carries
--            the email) is not a POS token and is never stale here. One place, so fn_staff_login and the two RLS
--            helpers can never differ.
-- INPUTS:    the caller's staff.login_valid_from
-- OUTPUT:    true = refuse (LOGIN_AGAIN in fn_staff_login; nothing readable in the RLS helpers)
-- TABLES:    none
-- LOCKS:     none (reads only the login)
-- CHECKS:    see PURPOSE. The time is compared to the second, because iat is whole seconds: a token issued in the
--            same second as the change is accepted.
-- CALLED BY: fn_staff_login, fn_rls_staff_business, fn_rls_staff_business_with
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_staff_token_stale(p_login_valid_from timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT NOT (auth.jwt() ? 'email') AND (
         NOT (auth.jwt() ? 'iat') OR NOT (auth.jwt() ? 'exp')
      OR (auth.jwt() ->> 'exp')::numeric - (auth.jwt() ->> 'iat')::numeric > 12 * 3600
      OR (p_login_valid_from IS NOT NULL
          AND (auth.jwt() ->> 'iat')::numeric < pg_catalog.date_part('epoch', pg_catalog.date_trunc('second', p_login_valid_from))))
$$;
ALTER FUNCTION public.fn_staff_token_stale(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_token_stale(timestamptz) FROM PUBLIC;
