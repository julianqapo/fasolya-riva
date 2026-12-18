-- fn_payment_gateway_own_secret() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  ONLINE PAYMENT GATEWAY RULE point 2 (owner, 2026-12-18, 0370), held by the table (DATABASE IS THE GATE RULE):
--           another account (other settings, or test and live) gets its own Vault secret (business_payment_gateway.secret_id),
--           never the old account's. The payment-gateway function makes a new secret for it and keeps the old one, renamed,
--           for the tries paid into the old account (customer_online_payment.gateway_secret_id, fn_online_payment_account).
--           Why: a later new password for the new account is written over its secret; had the old account's tries shared
--           it, they would be asked about with the new account's password. Example: Riva moves from store "riva-old" to
--           "riva-new" keeping the same password, then changes riva-new's password; Sara's try at riva-old, paid at 20:25,
--           would then be asked about with a password riva-old never had.
--           A new secret alone (the same account) is written over the same secret, so every try of that account is asked
--           about with the password that works now.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_payment_gateway_own_secret BEFORE UPDATE OF settings, is_test_mode, secret_id ON business_payment_gateway
--           FOR EACH ROW WHEN (OLD.settings IS DISTINCT FROM NEW.settings OR OLD.is_test_mode IS DISTINCT FROM NEW.is_test_mode)
-- TABLES:   none (the row itself)
-- LOCKS:    none (the row being updated)
-- ERRORS:   INVALID_VALUE when another account keeps the old secret

CREATE FUNCTION public.fn_payment_gateway_own_secret()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.secret_id = OLD.secret_id THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'another payment account gets its own secret', 'business_payment_gateway', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_payment_gateway_own_secret() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_payment_gateway_own_secret() FROM PUBLIC;

CREATE TRIGGER trg_payment_gateway_own_secret BEFORE UPDATE OF settings, is_test_mode, secret_id ON public.business_payment_gateway
  FOR EACH ROW WHEN (OLD.settings IS DISTINCT FROM NEW.settings OR OLD.is_test_mode IS DISTINCT FROM NEW.is_test_mode)
  EXECUTE FUNCTION public.fn_payment_gateway_own_secret();
