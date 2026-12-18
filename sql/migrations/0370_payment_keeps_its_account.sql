-- 0370_payment_keeps_its_account
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 2 (owner, 2026-12-18): each customer's online payment try keeps the account it is
--          paid into. customer_online_payment gets gateway_settings, gateway_secret_id and gateway_is_test_mode, a copy of
--          business_payment_gateway.settings, secret_id and is_test_mode made when the try is saved
--          (trg_online_payment_account, new) and never changed; every try already saved is given its account's row as it is
--          now. The payment-gateway and payment-sweep functions start and ask about a try with that copy
--          (cloud/functions/payment-gateway/account.ts: readTryAccount). Another account gets its own Vault secret
--          (trg_payment_gateway_own_secret, new); the payment-gateway function keeps the old secret, renamed, for the old
--          account's tries. trg_payment_gateway_not_while_paying (0359) is removed (owner, 2026-12-18: "the 1-hour block can
--          go"), and save_payment_gateway's comment no longer names it.
-- WHY:     the business keeps one account per provider, and saving another replaced it; a try was asked about with the
--          account as it is now. 0359 refused another account only for an hour after a try began, while the customer's way
--          back and the payment sweep ask for 24 hours. Example: Sara pays 30,000 at 20:25 into FastPay store "riva-old",
--          FastPay's status service is down, and at 21:40 Riva saves "riva-new": her try was looked for in riva-new, answered
--          "not found", and table 4 paid the 30,000 again. Now it is still asked at riva-old.
-- SAFE:    three new empty columns, filled for every saved row from its account's row before the new trigger exists (no
--          other trigger fires on them); their CHECK is NOT VALID (SAFE CONSTRAINT RULE). One guard trigger removed: nothing
--          refused before is needed now. save_payment_gateway is replaced with the same inputs; its comment
--          changes, and its secret check also refuses a secret a try of another business or provider keeps. Cloud only: both
--          tables are cloud only.
-- MATCHES: sql/tables/customer_online_payment.sql; sql/tables/business_payment_gateway.sql;
--          sql/triggers/fn_online_payment_account.sql; sql/triggers/fn_payment_gateway_own_secret.sql;
--          sql/rpc/save_payment_gateway.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 2
-- TESTS:   sql_test/attack/114_gateway_change_while_paying.sql

ALTER TABLE public.customer_online_payment
  ADD COLUMN gateway_settings jsonb NULL,
  ADD COLUMN gateway_secret_id uuid NULL,
  ADD COLUMN gateway_is_test_mode boolean NULL;

-- every saved try: its account's row as it is now (the best known; a try paid into an account replaced before 0370 was
-- already looked for in the new one)
UPDATE public.customer_online_payment p
   SET gateway_settings = g.settings, gateway_secret_id = g.secret_id, gateway_is_test_mode = g.is_test_mode
  FROM public.business_payment_gateway g
 WHERE g.id_business = p.id_business AND g.id = p.id_business_payment_gateway;

ALTER TABLE public.customer_online_payment ADD CONSTRAINT customer_online_payment_account_check
  CHECK (gateway_settings IS NOT NULL AND gateway_secret_id IS NOT NULL AND gateway_is_test_mode IS NOT NULL) NOT VALID;

DROP TRIGGER trg_payment_gateway_not_while_paying ON public.business_payment_gateway;
DROP FUNCTION public.fn_payment_gateway_not_while_paying();

-- triggers/fn_online_payment_account.sql
CREATE FUNCTION public.fn_online_payment_account()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT g.settings, g.secret_id, g.is_test_mode INTO NEW.gateway_settings, NEW.gateway_secret_id, NEW.gateway_is_test_mode
      FROM public.business_payment_gateway g WHERE g.id_business = NEW.id_business AND g.id = NEW.id_business_payment_gateway;
  ELSIF (NEW.gateway_settings, NEW.gateway_secret_id, NEW.gateway_is_test_mode)
        IS DISTINCT FROM (OLD.gateway_settings, OLD.gateway_secret_id, OLD.gateway_is_test_mode) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the account an online payment is paid into never changes', 'customer_online_payment', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_account() FROM PUBLIC;

CREATE TRIGGER trg_online_payment_account BEFORE INSERT OR UPDATE OF gateway_settings, gateway_secret_id, gateway_is_test_mode
  ON public.customer_online_payment FOR EACH ROW EXECUTE FUNCTION public.fn_online_payment_account();

-- triggers/fn_payment_gateway_own_secret.sql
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
  -- the business lock first (LOCK BEFORE READ RULE): a try saved at the same moment copies the account as it was before this
  -- save or as it is after it (trg_online_payment_account, 0370)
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
  -- nor one a try of another account keeps (0370: the old account's secret stays with its tries)
  IF EXISTS (SELECT 1 FROM public.business_payment_gateway WHERE secret_id = p_secret_id
               AND (id_business, provider) IS DISTINCT FROM (p_id_business, p_provider::varchar))
     OR EXISTS (SELECT 1 FROM public.customer_online_payment p
                  JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
                 WHERE p.gateway_secret_id = p_secret_id
                   AND (g.id_business, g.provider) IS DISTINCT FROM (p_id_business, p_provider::varchar)) THEN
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
