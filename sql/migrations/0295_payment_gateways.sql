-- 0295_payment_gateways
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE, the owner's part (owner, 2026-12-13):
--          - role fasolya_payments (NOLOGIN): the payment-gateway cloud function's database role; it may only call
--            save_payment_gateway and record_payment_gateway_test;
--          - table business_payment_gateway: a business's own ZainCash (later Qi Card) account, the secret kept in the
--            project's Vault, only its last 4 characters here; customers may pay with it only after the provider accepted
--            the logins (test_passed);
--          - table customer_online_payment: one row per customer's try to pay a bill online, the cloud its source of truth
--            in both modes; its functions come with the customer's "Pay online" (no row can exist before);
--          - fn_payment_gateway_settings_ok (the settings check the table and the save share), payment_gateway_owner (the
--            cloud function's owner check, with a fresh email login), save_payment_gateway, record_payment_gateway_test
--            (fasolya_payments only), set_payment_gateway_enabled and get_payment_gateways (the owner's Settings).
-- WHY:     Each business takes online payments into its own ZainCash or Qi Card account; Fasolya never holds the money.
--          Example: Riva enters the logins ZainCash gave her, the check passes, she switches it on, and table 4 can pay
--          25,000 IQD from the phone.
-- SAFE:    Only new objects. Logins get no right on either table (RLS on, no policy, no grant).
-- MATCHES: sql/tables/business_payment_gateway.sql, sql/tables/customer_online_payment.sql,
--          sql/rpc/fn_payment_gateway_settings_ok.sql, payment_gateway_owner.sql, save_payment_gateway.sql,
--          record_payment_gateway_test.sql, set_payment_gateway_enabled.sql, get_payment_gateways.sql;
--          sql/RULES.md ONLINE PAYMENT GATEWAY RULE; sql/INDEX.md (CLOUD ONLY)
-- TESTS:   sql_test/attack/91_payment_gateway.sql

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'fasolya_payments') THEN
    CREATE ROLE fasolya_payments NOLOGIN;
  END IF;
END $$;
GRANT USAGE ON SCHEMA public TO fasolya_payments;
-- the migration login may act as it (as for fasolya_billing, 0114), so the tests and the cloud function call the two
-- functions as this role. Logins (authenticated, anon) get nothing from this.
GRANT fasolya_payments TO CURRENT_USER;

-- rpc/fn_payment_gateway_settings_ok.sql
CREATE FUNCTION public.fn_payment_gateway_settings_ok(p_provider text, p_settings jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_typeof(p_settings) = 'object' AND CASE p_provider
    WHEN 'zaincash' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['client_id']
      AND pg_catalog.jsonb_typeof(p_settings -> 'client_id') = 'string'
      AND (p_settings ->> 'client_id') ~ '^[A-Za-z0-9._-]{8,100}$'
    WHEN 'qicard' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['terminal_id', 'username']
      AND pg_catalog.jsonb_typeof(p_settings -> 'terminal_id') = 'string' AND pg_catalog.jsonb_typeof(p_settings -> 'username') = 'string'
      AND (p_settings ->> 'terminal_id') ~ '^[^[:cntrl:]]{1,100}$' AND (p_settings ->> 'username') ~ '^[^[:cntrl:]]{1,100}$'
    ELSE false END, false)
$$;
ALTER FUNCTION public.fn_payment_gateway_settings_ok(text, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_payment_gateway_settings_ok(text, jsonb) FROM PUBLIC;

-- tables/business_payment_gateway.sql
CREATE TABLE public.business_payment_gateway (
  id            bigserial    NOT NULL,
  id_business   bigint       NOT NULL,
  provider      varchar(20)  NOT NULL,
  settings      jsonb        NOT NULL,
  secret_id     uuid         NOT NULL,
  secret_last4  varchar(4)   NOT NULL,
  is_test_mode  boolean      NOT NULL DEFAULT true,
  is_enabled    boolean      NOT NULL DEFAULT false,
  tested_at     timestamptz  NULL,
  test_passed   boolean      NOT NULL DEFAULT false,
  id_staff      bigint       NOT NULL,
  created_at    timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  updated_at    timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_payment_gateway_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_payment_gateway_id_key UNIQUE (id),
  CONSTRAINT business_payment_gateway_provider_key UNIQUE (id_business, provider),
  CONSTRAINT business_payment_gateway_secret_key UNIQUE (secret_id),
  CONSTRAINT business_payment_gateway_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_payment_gateway_staff_fkey FOREIGN KEY (id_business, id_staff) REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT business_payment_gateway_provider_check CHECK (provider IN ('zaincash', 'qicard')),
  CONSTRAINT business_payment_gateway_settings_check CHECK (public.fn_payment_gateway_settings_ok(provider, settings)),
  CONSTRAINT business_payment_gateway_last4_check CHECK (pg_catalog.char_length(secret_last4) = 4),
  CONSTRAINT business_payment_gateway_enabled_check CHECK (NOT is_enabled OR test_passed),
  CONSTRAINT business_payment_gateway_tested_check CHECK (NOT test_passed OR tested_at IS NOT NULL)
);
ALTER TABLE public.business_payment_gateway ENABLE ROW LEVEL SECURITY;

-- tables/customer_online_payment.sql
CREATE TABLE public.customer_online_payment (
  id                           bigserial      NOT NULL,
  id_business                  bigint         NOT NULL,
  id_reservation               bigint         NOT NULL,
  id_customer                  uuid           NOT NULL,
  id_business_payment_gateway  bigint         NOT NULL,
  amount                       numeric(19,3)  NOT NULL,
  id_currency                  bigint         NOT NULL,
  status                       varchar(20)    NOT NULL DEFAULT 'pending',
  provider_ref                 varchar(100)   NULL,
  failure_reason               varchar(500)   NULL,
  id_reservation_transaction   bigint         NULL,
  created_at                   timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  paid_at                      timestamptz    NULL,
  updated_at                   timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_online_payment_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_online_payment_id_key UNIQUE (id),
  CONSTRAINT customer_online_payment_ref_key UNIQUE (id_business_payment_gateway, provider_ref),
  CONSTRAINT customer_online_payment_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_reservation_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_customer_fkey FOREIGN KEY (id_customer) REFERENCES public.customer (id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_gateway_fkey FOREIGN KEY (id_business, id_business_payment_gateway)
    REFERENCES public.business_payment_gateway (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_amount_check CHECK (amount > 0),
  CONSTRAINT customer_online_payment_status_check CHECK (status IN ('pending', 'paid', 'failed', 'cancelled', 'refunded')),
  CONSTRAINT customer_online_payment_paid_check CHECK ((paid_at IS NOT NULL) = (status IN ('paid', 'refunded'))),
  CONSTRAINT customer_online_payment_failure_check CHECK (failure_reason IS NULL OR status = 'failed'),
  CONSTRAINT customer_online_payment_transaction_check CHECK (id_reservation_transaction IS NULL OR status IN ('paid', 'refunded')),
  CONSTRAINT customer_online_payment_ref_check CHECK (status NOT IN ('paid', 'refunded') OR provider_ref IS NOT NULL)
);
ALTER TABLE public.customer_online_payment ENABLE ROW LEVEL SECURITY;

-- rpc/payment_gateway_owner.sql
CREATE FUNCTION public.payment_gateway_owner(p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; g record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, made in the last 10 minutes
  IF p_provider IS NULL OR p_provider NOT IN ('zaincash', 'qicard') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose zaincash or qicard', 'business_payment_gateway', l.o_id_business);
  END IF;
  SELECT secret_id, is_test_mode INTO g FROM public.business_payment_gateway WHERE id_business = l.o_id_business AND provider = p_provider;
  RETURN pg_catalog.jsonb_build_object('id_business', l.o_id_business, 'id_staff', l.o_id_staff,
    'secret_id', g.secret_id, 'is_test_mode', g.is_test_mode);
END
$$;
ALTER FUNCTION public.payment_gateway_owner(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.payment_gateway_owner(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.payment_gateway_owner(text) TO authenticated;

-- rpc/save_payment_gateway.sql
CREATE FUNCTION public.save_payment_gateway(p_id_business bigint, p_id_staff bigint, p_provider text, p_settings jsonb,
  p_is_test_mode boolean, p_secret_id uuid, p_secret_last4 text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closed timestamptz; v_row record;
BEGIN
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

-- rpc/record_payment_gateway_test.sql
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

-- rpc/set_payment_gateway_enabled.sql
CREATE FUNCTION public.set_payment_gateway_enabled(p_provider text, p_is_enabled boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_passed boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  IF p_is_enabled IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether customers may pay online', 'business_payment_gateway', l.o_id_business);
  END IF;
  SELECT id, test_passed INTO v_id, v_passed FROM public.business_payment_gateway
   WHERE id_business = l.o_id_business AND provider = p_provider FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no payment account saved for this provider', 'business_payment_gateway', l.o_id_business);
  END IF;
  IF p_is_enabled AND NOT v_passed THEN
    PERFORM public.fn_raise('GATEWAY_NOT_TESTED', 'the provider refused these logins at their last check: fix them first', 'business_payment_gateway', v_id);
  END IF;
  UPDATE public.business_payment_gateway SET is_enabled = p_is_enabled, id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = v_id;
  RETURN pg_catalog.jsonb_build_object('provider', p_provider, 'is_enabled', p_is_enabled);
END
$$;
ALTER FUNCTION public.set_payment_gateway_enabled(text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_payment_gateway_enabled(text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_payment_gateway_enabled(text, boolean) TO authenticated;

-- rpc/get_payment_gateways.sql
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
