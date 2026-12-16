-- save_payment_gateway(p_id_business bigint, p_id_staff bigint, p_provider text, p_settings jsonb, p_is_test_mode boolean,
--                      p_secret_id uuid, p_secret_last4 text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE: saves a business's provider account after the payment-gateway cloud function has
--            checked the owner (payment_gateway_owner, with the owner's own login), checked the logins with the provider
--            (it gave a login for them) and put the secret in the Vault. A first save makes the row, switched off; a
--            later one replaces the settings and keeps whether customers may pay. Either way the row says the check just
--            passed (tested_at, test_passed), since the cloud function saves nothing the provider refused.
-- INPUTS:    p_id_business    the business (from payment_gateway_owner's answer for the owner's login)
--            p_id_staff       the owner (the same)
--            p_provider       'zaincash', 'qicard' or 'fastpay'
--            p_settings       what is not secret (fn_payment_gateway_settings_ok)
--            p_is_test_mode   true: the provider's test server; false: the live one
--            p_secret_id      the Vault secret holding the provider's secret
--            p_secret_last4   that secret's last 4 characters
-- OUTPUT:    {"id": the row, "is_enabled": whether customers may pay with it}
-- TABLES:    business (read), staff (read), business_payment_gateway (insert or update)
-- LOCKS:     the business lock (pg_advisory_xact_lock, 0359: the one start_online_payment holds while it saves a try) →
--            business (FOR SHARE: not closed while saving) → the business's owner row (FOR SHARE) → the row (one
--            INSERT … ON CONFLICT statement)
-- CHECKS:    the business exists and is not closed (NOT_FOUND, BUSINESS_CLOSED); the staff member is its active owner
--            (NO_PERMISSION); a known provider with its settings (INVALID_VALUE); a secret id and its last 4 characters
--            (INVALID_VALUE); a Vault secret no other row holds (the table's UNIQUE: INVALID_VALUE); a new account (other
--            settings, or test to live) only while no customer may still be paying into the old one (the table's
--            trg_payment_gateway_not_while_paying: PAYMENTS_IN_PROGRESS, 0359); a new secret alone is always saved
-- RECORD:    no Log row (the cloud's Log of a hybrid business is read-only, SYNC LOCK GUARD): the row keeps who set it
--            (id_staff) and when (updated_at)
-- CALLED BY: cloud/functions/payment-gateway, as the role fasolya_payments, in the same transaction that wrote the Vault
-- ACCESS:    granted only to fasolya_payments, never to logins (whose call would choose the business: RPC ONLY RULE).
--            SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NOT_FOUND, BUSINESS_CLOSED, NO_PERMISSION, INVALID_VALUE, PAYMENTS_IN_PROGRESS

CREATE FUNCTION public.save_payment_gateway(p_id_business bigint, p_id_staff bigint, p_provider text, p_settings jsonb,
  p_is_test_mode boolean, p_secret_id uuid, p_secret_last4 text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closed timestamptz; v_row record;
BEGIN
  -- the business lock first (LOCK BEFORE READ RULE): a try saved at the same moment is either seen by the table's guard
  -- (trg_payment_gateway_not_while_paying, 0359) or started after the change, with the new account
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT closed_at INTO v_closed FROM public.business WHERE id = p_id_business FOR SHARE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business);
  END IF;
  IF v_closed IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', 'this business is closed', 'business', p_id_business);
  END IF;
  PERFORM 1 FROM public.staff WHERE id_business = p_id_business AND id = p_id_staff AND is_admin AND is_active AND NOT is_deleted FOR SHARE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'only the owner saves the payment logins', 'staff', p_id_staff);
  END IF;
  IF p_provider IS NULL OR NOT public.fn_payment_gateway_settings_ok(p_provider, p_settings) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the provider or its settings are not right', 'business_payment_gateway', p_id_business);
  END IF;
  IF p_is_test_mode IS NULL OR p_secret_id IS NULL OR p_secret_last4 IS NULL OR pg_catalog.char_length(p_secret_last4) <> 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say test or live, and give the saved secret', 'business_payment_gateway', p_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business_payment_gateway WHERE secret_id = p_secret_id
               AND (id_business, provider) IS DISTINCT FROM (p_id_business, p_provider::varchar)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'that secret belongs to another account', 'business_payment_gateway', p_id_business);
  END IF;

  INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, is_test_mode,
    is_enabled, tested_at, test_passed, id_staff, created_at, updated_at)
  VALUES (p_id_business, p_provider, p_settings, p_secret_id, p_secret_last4, p_is_test_mode, false, pg_catalog.now(), true,
    p_id_staff, pg_catalog.now(), pg_catalog.now())
  ON CONFLICT (id_business, provider) DO UPDATE
    SET settings = EXCLUDED.settings, secret_id = EXCLUDED.secret_id, secret_last4 = EXCLUDED.secret_last4,
        is_test_mode = EXCLUDED.is_test_mode, tested_at = EXCLUDED.tested_at, test_passed = true,
        id_staff = EXCLUDED.id_staff, updated_at = EXCLUDED.updated_at
  RETURNING id, is_enabled INTO v_row;
  RETURN pg_catalog.jsonb_build_object('id', v_row.id, 'is_enabled', v_row.is_enabled);
END
$$;
ALTER FUNCTION public.save_payment_gateway(bigint, bigint, text, jsonb, boolean, uuid, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.save_payment_gateway(bigint, bigint, text, jsonb, boolean, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_payment_gateway(bigint, bigint, text, jsonb, boolean, uuid, text) TO fasolya_payments;
