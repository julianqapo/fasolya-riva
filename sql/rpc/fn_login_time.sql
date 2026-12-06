-- fn_login_time() RETURNS timestamptz
--
-- RUNS ON:   both
-- PURPOSE:   STAFF TOKEN RULE point 1: the time a logout is dated with (staff.login_valid_from), the clock the logins
--            themselves carry. On the shop PC that is the time its program gives (app.login_now, set for every
--            transaction by shop-pc/server/src/database/db.ts): its own clock, corrected by the cloud's while it is wrong (LOCAL
--            CLOCK RULE). Anywhere else, and when nothing is given, the database's own clock (now()).
--            Why: the PC signs logins with the corrected time; dated with its wrong clock, a logout missed the logins it
--            must end, or ended the new ones. Example: the clock a day ahead, Omar's new password was refused until the next
--            day; a day behind, the phone still logged in with his old password kept working.
-- INPUTS:    none
-- OUTPUT:    the time, never NULL
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    only where app.origin = 'local': the cloud never takes a time a connection set, so an old time could never
--            keep a stolen login alive there. On the shop PC only its program sets it: tablets call public functions only.
-- CALLED BY: update_staff, apply_owner_pos_password, fn_staff_token_stale (a logout dated later counts as now, 0227); (a guard test, attack 19 S09, refuses any other date for login_valid_from)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_login_time()
RETURNS timestamptz
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN pg_catalog.current_setting('app.origin', true) = 'local'
               AND COALESCE(pg_catalog.current_setting('app.login_now', true), '') <> ''
              THEN pg_catalog.current_setting('app.login_now', true)::timestamptz
              ELSE pg_catalog.now() END
$$;
ALTER FUNCTION public.fn_login_time() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_login_time() FROM PUBLIC;
