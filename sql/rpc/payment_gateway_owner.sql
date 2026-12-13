-- payment_gateway_owner(p_provider text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE: the payment-gateway cloud function asks this with the caller's own login before it
--            touches a provider or the Vault: is this the business's owner, logged in with their own email code (at any time:
--            owner, 2026-12-13, 0310), and which Vault secret does the business already hold for this provider. Only then
--            does the cloud function check the logins with the provider and save them (save_payment_gateway, as
--            fasolya_payments).
--            Why the email login: these logins decide where the customers' money goes. Example: a waiter who saw the owner's
--            POS password must not be able to put his own ZainCash account on Riva's bills.
--            Why at any time (replaced 0310: "made in the last 10 minutes", OWNER REAUTH RULE): the owner had to log out and
--            in again just to save a payment account. Example: Riva, signed in since the morning, typed Qi Card's logins and
--            was told to sign in again.
-- INPUTS:    p_provider   'zaincash', 'qicard' or 'fastpay'
-- OUTPUT:    {"id_business", "id_staff", "secret_id": the saved secret's Vault id, or null, "is_test_mode": the saved
--             choice, or null}
-- TABLES:    business_payment_gateway (read)
-- LOCKS:     the business lock (fn_staff_login); reads only
-- CHECKS:    the owner only (fn_staff_login(NULL, true), NO_PERMISSION); the owner's email login, not the POS login
--            (the token's amr holds an email code, 'otp'; a POS token has none: EMAIL_LOGIN_NEEDED); a business that is not closed (BUSINESS_CLOSED); a known provider (INVALID_VALUE)
-- RECORD:    none: it writes nothing
-- CALLED BY: cloud/functions/payment-gateway, with the owner's login
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, BUSINESS_CLOSED, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.payment_gateway_owner(p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; g record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  -- the owner's email login, at any time (0310); a POS login has no email code in its amr
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array'
                   THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a WHERE a ->> 'method' = 'otp') THEN
    PERFORM public.fn_raise('EMAIL_LOGIN_NEEDED', 'payment accounts are changed from the owner''s email login, not the POS login',
      'staff', l.o_id_staff);
  END IF;
  IF p_provider IS NULL OR p_provider NOT IN ('zaincash', 'qicard', 'fastpay') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose zaincash, qicard or fastpay', 'business_payment_gateway', l.o_id_business);
  END IF;
  SELECT secret_id, is_test_mode INTO g FROM public.business_payment_gateway WHERE id_business = l.o_id_business AND provider = p_provider;
  RETURN pg_catalog.jsonb_build_object('id_business', l.o_id_business, 'id_staff', l.o_id_staff,
    'secret_id', g.secret_id, 'is_test_mode', g.is_test_mode);
END
$$;
ALTER FUNCTION public.payment_gateway_owner(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.payment_gateway_owner(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.payment_gateway_owner(text) TO authenticated;
