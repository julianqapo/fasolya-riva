-- 0359_no_account_change_while_paying
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 2: a business's payment account (business_payment_gateway.settings, or
--          is_test_mode) changes only once no customer may still be paying into the old one: while a try of it is pending
--          and under an hour old (customer_online_payment.status, created_at), save_payment_gateway is refused with
--          PAYMENTS_IN_PROGRESS, and so is any change straight to the table (trg_payment_gateway_not_while_paying). A new
--          secret alone (the same account) is always saved. save_payment_gateway takes the business lock first, the one
--          start_online_payment and start_debt_payment hold while they save a try.
-- WHY:     a try is asked about with the account as it is now, never as it was when it began, so a try paid into the old
--          account was looked for in the new one, answered "not found" and stayed pending for ever: on no bill, not in
--          Corrections, and the bill asked for the money again. Example: Sara (customer_online_payment.id 812, amount 40,000
--          IQD, provider_ref 'fasolya7x812') is on FastPay's page when Riva saves store "riva-new" over "riva-old"; Sara
--          pays into riva-old, riva-new never knows the order, and table 4 pays the 40,000 again.
-- SAFE:    one replaced function with the same inputs and output; one guard trigger that checks only a change made from now
--          on (no saved row is checked). Cloud only: both tables are cloud only.
-- MATCHES: sql/rpc/save_payment_gateway.sql; sql/triggers/fn_payment_gateway_not_while_paying.sql;
--          sql/tables/business_payment_gateway.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 2
-- TESTS:   sql_test/attack/114_gateway_change_while_paying.sql

-- rpc/save_payment_gateway.sql
CREATE OR REPLACE FUNCTION public.save_payment_gateway(p_id_business bigint, p_id_staff bigint, p_provider text, p_settings jsonb,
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

-- triggers/fn_payment_gateway_not_while_paying.sql
CREATE FUNCTION public.fn_payment_gateway_not_while_paying()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(NEW.id_business);
  IF EXISTS (SELECT 1 FROM public.customer_online_payment p
              WHERE p.id_business = NEW.id_business AND p.id_business_payment_gateway = NEW.id
                AND p.status = 'pending' AND p.created_at > pg_catalog.now() - interval '1 hour') THEN
    PERFORM public.fn_raise('PAYMENTS_IN_PROGRESS', 'a customer is paying online with this account right now; try again in a few minutes',
      'business_payment_gateway', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_payment_gateway_not_while_paying() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_payment_gateway_not_while_paying() FROM PUBLIC;

CREATE TRIGGER trg_payment_gateway_not_while_paying BEFORE UPDATE OF settings, is_test_mode ON public.business_payment_gateway
  FOR EACH ROW WHEN (OLD.settings IS DISTINCT FROM NEW.settings OR OLD.is_test_mode IS DISTINCT FROM NEW.is_test_mode)
  EXECUTE FUNCTION public.fn_payment_gateway_not_while_paying();
