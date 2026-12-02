-- fn_owner_reauth() RETURNS void
--
-- RUNS ON:   cloud only
-- PURPOSE:   OWNER REAUTH RULE: the owner's most dangerous actions on the cloud (closing the business, pairing a server,
--            switching modes, changing the owner's email) need the owner's own Supabase login made in the last 10
--            minutes, with a code sent to the email (EMAIL CODE LOGIN RULE; 0186: a password login no longer counts). A POS login (staff app username and password, reachable from the internet)
--            and a phone left unlocked with an old session are both refused. One place, so the four can never differ.
-- INPUTS:    none (reads the login)
-- OUTPUT:    nothing; raises when the login is not a fresh owner login
-- TABLES:    none
-- LOCKS:     none (reads only the login)
-- CHECKS:    a Supabase login (auth.uid()) whose token says the password was typed, or an email code was entered, in
--            the last 10 minutes (amr method 'otp' only, 0186; a refreshed token keeps the old time). A POS token has
--            no amr: the login servers never add one; a password login made through Supabase's own sign-up gets nothing (REAUTH_NEEDED)
-- CALLED BY: approve_local_server, close_business, request_mode_switch, go_back_to_cloud, request_email_change, each
--            right after fn_staff_login(NULL, true)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    REAUTH_NEEDED

CREATE FUNCTION public.fn_owner_reauth()
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_auth_at double precision;
BEGIN
  SELECT pg_catalog.max((a ->> 'timestamp')::double precision) INTO v_auth_at
    FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array' THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
   WHERE a ->> 'method' = 'otp';
  IF auth.uid() IS NULL OR v_auth_at IS NULL OR pg_catalog.to_timestamp(v_auth_at) < pg_catalog.now() - interval '10 minutes' THEN
    PERFORM public.fn_raise('REAUTH_NEEDED', 'log in again with the code sent to your email first', 'staff', NULL);
  END IF;
END
$$;
ALTER FUNCTION public.fn_owner_reauth() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_owner_reauth() FROM PUBLIC;
