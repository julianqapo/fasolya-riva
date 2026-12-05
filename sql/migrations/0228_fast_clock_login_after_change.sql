-- 0228_fast_clock_login_after_change
--
-- RUNS ON: both
-- WHAT:    fn_staff_token_stale also refuses a login issued more than a minute after the right time now (signed while a shop
--          PC's clock was fast) when the login changed in the hour before its issue time.
-- WHY:     0227 made a change dated in the future count as now. The other way round stayed open: a login signed while the clock
--          was fast carried a later time than a change made once the clock was right, so it outlived that change. Example: the
--          clock 40 minutes fast, Omar logged in at 14:00 (the PC said 14:40); the clock was set right at 14:10 and Riva changed
--          his password at 14:15 because he quit; his tablet still worked until 14:40. A login is never more than an hour ahead
--          (jwt.ts: verifyJwt), so it was made at most an hour before its time: a change in that hour may come after it.
-- SAFE:    The same function, inputs and callers. A login with a normal time (every one on the cloud, and on a PC whose clock is
--          right) is compared exactly as before; the minute covers the cloud's signing function and database differing by a
--          second. A login refused by it only logs in again.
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
                LEAST(p_login_valid_from, public.fn_login_time()))))
      -- 0228: a login from a clock that was fast, issued after a change it may predate (the change within its possible hour)
      OR (p_login_valid_from IS NOT NULL
          AND (auth.jwt() ->> 'iat')::numeric > pg_catalog.date_part('epoch', public.fn_login_time()) + 60
          AND pg_catalog.date_part('epoch', LEAST(p_login_valid_from, public.fn_login_time())) >= (auth.jwt() ->> 'iat')::numeric - 3600))
$$;
ALTER FUNCTION public.fn_staff_token_stale(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_token_stale(timestamptz) FROM PUBLIC;
