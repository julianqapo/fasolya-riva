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
--            same second as the change is accepted. A login_valid_from later than the right time now (fn_login_time) counts
--            as now (0227). Why: a shop PC whose clock was fast with no internet dated a password change in its future; once
--            the clock was set right, every new login was older than it. Example: the clock 3 hours fast, Riva changed Omar's
--            password at 20:00 (the PC said 23:00); his new login was refused until 23:00.
--            A login issued more than a minute after the right time now (signed while the clock was fast; jwt.ts: verifyJwt
--            refuses more than an hour) is refused when the login changed in the hour before its issue time (0228), since it
--            may have been made before that change. Why: it carried a later time than the change, so it stayed alive after
--            it. Example: the clock 40 minutes fast, Omar logged in at 14:00 (the PC said 14:40); the clock was set right at
--            14:10 and Riva changed his password at 14:15 because he quit; his tablet still worked until 14:40. Such a login
--            only logs in again. The minute: the cloud's signing function and its database may differ by a second.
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
          -- 0227: a logout dated after the right time now counts as now (a clock that was fast, then set right)
          AND (auth.jwt() ->> 'iat')::numeric < pg_catalog.date_part('epoch', pg_catalog.date_trunc('second',
                LEAST(p_login_valid_from, public.fn_login_time()))))
      -- 0228: a login from a clock that was fast, issued after a change it may predate (the change within its possible hour)
      OR (p_login_valid_from IS NOT NULL
          AND (auth.jwt() ->> 'iat')::numeric > pg_catalog.date_part('epoch', public.fn_login_time()) + 60
          AND pg_catalog.date_part('epoch', LEAST(p_login_valid_from, public.fn_login_time())) >= (auth.jwt() ->> 'iat')::numeric - 3600))
$$;
ALTER FUNCTION public.fn_staff_token_stale(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_token_stale(timestamptz) FROM PUBLIC;
