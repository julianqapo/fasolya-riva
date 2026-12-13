-- record_payment_gateway_test(p_id_business bigint, p_provider text, p_passed boolean) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE: "Test connection" on a saved account. The payment-gateway cloud function checked
--            the owner (payment_gateway_owner), read the secret from the Vault and asked the provider for a login; this
--            records the answer. A failed check also switches online payment off, so no customer is sent to a provider
--            that refuses the business. Example: Riva's ZainCash contract ends; her next test fails, and customers no
--            longer see "Pay online" until she saves new logins.
-- INPUTS:    p_id_business   the business (from payment_gateway_owner's answer for the owner's login)
--            p_provider      'zaincash', 'qicard' or 'fastpay'
--            p_passed        what the provider answered: true, it gave a login; false, it refused the logins
-- OUTPUT:    {"test_passed", "is_enabled"}
-- TABLES:    business_payment_gateway (update)
-- LOCKS:     the row (FOR UPDATE)
-- CHECKS:    the account exists for that business and provider (NOT_FOUND); an answer (INVALID_VALUE)
-- RECORD:    no Log row (as save_payment_gateway): the row keeps when it was checked (tested_at)
-- CALLED BY: cloud/functions/payment-gateway, as the role fasolya_payments
-- ACCESS:    granted only to fasolya_payments, never to logins (a login could record a check that never happened).
--            SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.record_payment_gateway_test(p_id_business bigint, p_provider text, p_passed boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id bigint; v_on boolean;
BEGIN
  IF p_passed IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether the check passed', 'business_payment_gateway', p_id_business);
  END IF;
  SELECT id INTO v_id FROM public.business_payment_gateway WHERE id_business = p_id_business AND provider = p_provider FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no payment account saved for this provider', 'business_payment_gateway', p_id_business);
  END IF;
  UPDATE public.business_payment_gateway
     SET tested_at = pg_catalog.now(), test_passed = p_passed, is_enabled = is_enabled AND p_passed, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = v_id
  RETURNING is_enabled INTO v_on;
  RETURN pg_catalog.jsonb_build_object('test_passed', p_passed, 'is_enabled', v_on);
END
$$;
ALTER FUNCTION public.record_payment_gateway_test(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_payment_gateway_test(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_payment_gateway_test(bigint, text, boolean) TO fasolya_payments;
