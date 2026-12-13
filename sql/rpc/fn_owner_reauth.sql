-- fn_owner_reauth() RETURNS void
--
-- RUNS ON:   cloud only
-- PURPOSE:   OWNER REAUTH RULE: the owner's most dangerous actions on the cloud (closing the business, pairing a server,
--            switching modes, a new shop PC password, changing the owner's email) need the owner's own Supabase login,
--            made with a code sent to the email (EMAIL CODE LOGIN RULE; 0186: a password login no longer counts), at any
--            time (owner, 2026-12-13, 0313: "Drop it too"; replaced: a login made in the last 10 minutes). A POS login (staff
--            app username and password, reachable from the internet) is refused. One place, so the six can never differ.
--            Why any time: the owner was sent to sign in again in the middle of a day's work. Example: Riva, signed in
--            since 9 am, approves her new shop PC at 6 pm with no new code.
-- INPUTS:    none (reads the login)
-- OUTPUT:    nothing; raises when the login is not the owner's email login
-- TABLES:    none
-- LOCKS:     none (reads only the login)
-- CHECKS:    a Supabase login (auth.uid()) whose token says an email code was entered (amr method 'otp' only, 0186; a
--            refreshed token keeps it). A POS token has no amr: the login servers never add one; a password login made
--            through Supabase's own sign-up gets nothing (EMAIL_LOGIN_NEEDED)
-- CALLED BY: approve_local_server, close_business, request_mode_switch, go_back_to_cloud, request_email_change,
--            request_owner_pos_password, each right after fn_staff_login(NULL, true)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    EMAIL_LOGIN_NEEDED (0311; replaced: REAUTH_NEEDED)

CREATE FUNCTION public.fn_owner_reauth()
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array'
                                                          THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
        WHERE a ->> 'method' = 'otp') THEN
    PERFORM public.fn_raise('EMAIL_LOGIN_NEEDED', 'only the owner''s email login may do this, never the POS login', 'staff', NULL);
  END IF;
END
$$;
ALTER FUNCTION public.fn_owner_reauth() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_owner_reauth() FROM PUBLIC;
