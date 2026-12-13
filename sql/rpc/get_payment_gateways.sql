-- get_payment_gateways() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE: the owner's Online payments card: each provider account the business saved, with
--            what is not secret, the secret's last 4 characters only, test or live, whether customers may pay with it and
--            the last check. The secret itself is never read here (it is in the Vault).
-- INPUTS:    none
-- OUTPUT:    [{"provider", "settings", "secret_last4", "is_test_mode", "is_enabled", "tested_at", "test_passed",
--              "updated_at"}], by provider; [] before anything is saved
-- TABLES:    business_payment_gateway (read)
-- LOCKS:     the business lock (fn_staff_login); reads only
-- CHECKS:    the owner only (fn_staff_login(NULL, true), NO_PERMISSION)
-- RECORD:    none: it writes nothing
-- CALLED BY: the owner's Settings → Business page (staff app, on <type>.fasolya.com)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, BUSINESS_CLOSED

CREATE FUNCTION public.get_payment_gateways()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('provider', g.provider, 'settings', g.settings,
      'secret_last4', g.secret_last4, 'is_test_mode', g.is_test_mode, 'is_enabled', g.is_enabled, 'tested_at', g.tested_at,
      'test_passed', g.test_passed, 'updated_at', g.updated_at) ORDER BY g.provider)
    FROM public.business_payment_gateway g WHERE g.id_business = l.o_id_business), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.get_payment_gateways() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_payment_gateways() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_payment_gateways() TO authenticated;
