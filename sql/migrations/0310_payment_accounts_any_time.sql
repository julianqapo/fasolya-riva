-- 0310_payment_accounts_any_time
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 2: payment_gateway_owner, which the payment-gateway cloud function asks before it
--          saves or tests a business's ZainCash, FastPay or Qi Card account, takes the owner's email login at any time; it no
--          longer asks for one made in the last 10 minutes (fn_owner_reauth). The owner's POS login is still refused, now with
--          its own code, EMAIL_LOGIN_NEEDED (CLEAR ERRORS: REAUTH_NEEDED says "within 10 minutes", which is no longer true here).
-- WHY:     Owner, 2026-12-13: "they should be able to change it no matter how long they have been logged in." Example: Riva,
--          signed in since the morning, typed Qi Card's logins and was told to sign in again within 10 minutes. A waiter who
--          saw the owner's POS password still cannot put his own account on Riva's bills: the POS login has no email code.
-- SAFE:    The same function with the same input, replaced; no table changes. Cloud only, as the function.
-- MATCHES: sql/rpc/payment_gateway_owner.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 2, OWNER REAUTH RULE

-- rpc/payment_gateway_owner.sql
CREATE OR REPLACE FUNCTION public.payment_gateway_owner(p_provider text)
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
