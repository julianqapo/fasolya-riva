-- note_passkey_signup(p_ip inet) RETURNS void
--
-- RUNS ON:   cloud only
-- PURPOSE:   Counts one customer account made with Face ID or a fingerprint (PASSKEY SIGN-UP RULE): refuses the 31st from
--            the same address within an hour, else saves a row. Rows older than 24 hours are deleted on the way, so the
--            table never grows (it is only a counter, and an address is personal data).
--            Example: a script asks for 10,000 accounts from one address; the 31st and after are refused for an hour.
-- INPUTS:    the phone's address, as the cloud's proxy saw it (the cloud function reads it, never the phone)
-- OUTPUT:    nothing
-- TABLES:    passkey_signup (insert, delete of rows older than 24 hours)
-- LOCKS:     this address's own advisory lock, before the count: two sign-ups at the same moment from one address are
--            counted one after the other (LOCK BEFORE READ)
-- CHECKS:    an address (INVALID_VALUE); fewer than 30 in its last hour (SIGNUP_LIMIT)
-- CALLED BY: the customer-signup cloud function, with the project's database login, before it makes the account
-- ACCESS:    internal, never granted to logins. SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    INVALID_VALUE, SIGNUP_LIMIT

CREATE FUNCTION public.note_passkey_signup(p_ip inet)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_ip IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'no address', NULL, NULL); END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('passkey_signup ' || p_ip::text, 0));

  DELETE FROM public.passkey_signup WHERE made_at < pg_catalog.now() - interval '24 hours';
  IF (SELECT pg_catalog.count(*) FROM public.passkey_signup
       WHERE ip = p_ip AND made_at > pg_catalog.now() - interval '1 hour') >= 30 THEN
    PERFORM public.fn_raise('SIGNUP_LIMIT', 'too many new accounts from this address in the last hour', NULL, NULL);
  END IF;
  INSERT INTO public.passkey_signup (ip) VALUES (p_ip);
END
$$;
ALTER FUNCTION public.note_passkey_signup(inet) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.note_passkey_signup(inet) FROM PUBLIC;
