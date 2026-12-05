-- 0227_future_logout_counts_as_now
--
-- RUNS ON: both
-- WHAT:    fn_staff_token_stale compares a login with LEAST(login_valid_from, fn_login_time()): a logout dated after the
--          right time now counts as now.
-- WHY:     A shop PC with no internet trusts its own clock (LOCAL CLOCK RULE). Fast, it dated a password change in its future;
--          once the internet came back and the clock was set right, every new login carried an earlier time and was refused
--          as "made before the change". Example: the PC woke up 3 hours fast with the internet down; at 20:00 (the PC said
--          23:00) Riva changed Omar's password; at 20:05 the clock was right, and his new login answered "log in again" until
--          23:00. The cloud's copy (view only) had the same 3 hours, since login_valid_from is synced.
-- SAFE:    The same function, inputs and callers; a logout dated in the past (every normal one) is compared exactly as before.
-- ACCEPTED: a login made with the old password while the clock was fast, at most an hour ahead (the PC refuses more), works
--          until the right time reaches it.
-- MATCHES: sql/rpc/fn_staff_token_stale.sql

-- rpc/fn_staff_token_stale.sql
CREATE OR REPLACE FUNCTION public.fn_staff_token_stale(p_login_valid_from timestamptz)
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
                LEAST(p_login_valid_from, public.fn_login_time())))))
$$;
ALTER FUNCTION public.fn_staff_token_stale(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_token_stale(timestamptz) FROM PUBLIC;
