-- 0093_owner_reauth_accepts_email_code
--
-- RUNS ON: cloud
-- WHAT:    OWNER REAUTH RULE: fn_owner_reauth accepts the owner's Supabase login made in the last 10 minutes with the
--          password OR with a code sent to the email (amr method 'password' or 'otp'). Owners and customers may log in
--          either way (owner's decision, 2026-11-24). A POS login still has no amr and is still refused.
-- WHY:     the check read only amr method 'password', so an owner who logged in with an email code was refused every
--          time. Example: Riva logs in with the code from her email and taps "Approve this server"; the database said
--          "type your password again", and she has no password to type. The protection stays: someone holding her
--          unlocked phone still needs her password or her mailbox at that moment.
-- MATCHES: sql/rpc/fn_owner_reauth.sql; sql/RULES.md OWNER REAUTH RULE, OWNER EMAIL CHANGE RULE, ERROR LAYERS RULE

-- rpc/fn_owner_reauth.sql
CREATE OR REPLACE FUNCTION public.fn_owner_reauth()
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_auth_at double precision;
BEGIN
  SELECT pg_catalog.max((a ->> 'timestamp')::double precision) INTO v_auth_at
    FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array' THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
   WHERE a ->> 'method' IN ('password', 'otp');
  IF auth.uid() IS NULL OR v_auth_at IS NULL OR pg_catalog.to_timestamp(v_auth_at) < pg_catalog.now() - interval '10 minutes' THEN
    PERFORM public.fn_raise('REAUTH_NEEDED', 'log in again with your email (password or email code) first', 'staff', NULL);
  END IF;
END
$$;
ALTER FUNCTION public.fn_owner_reauth() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_owner_reauth() FROM PUBLIC;
