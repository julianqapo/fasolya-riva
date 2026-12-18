-- business_payment_gateway:
-- -id
-- -id_business
-- -provider
-- -settings
-- -secret_id
-- -secret_last4
-- -is_test_mode
-- -is_enabled
-- -tested_at
-- -test_passed
-- -id_staff
-- -created_at
-- -updated_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       A business's own online payment account with a provider (ONLINE PAYMENT GATEWAY RULE, owner 2026-12-13):
--                ZainCash and FastPay (0299), Qi Card next. The owner enters the logins their provider gave them; customers then pay
--                that business's bills online, straight into the business's own account. Fasolya never holds the money.
--                One row per business and provider.
--                Why the secret is not in this table: it lets anyone take or refund the business's money. It is kept
--                encrypted in the project's Vault (vault.secrets, named payment_gateway/<id_business>/<provider>) and only
--                the payment-gateway cloud function reads it, at the moment it calls the provider; this row keeps only its
--                id and its last 4 characters, so the owner sees which one is saved. Example: a waiter who opens the
--                owner's Settings on a shared tablet sees ••••7Pef, never the secret.
--                Why cloud only: the provider talks only to the cloud, and customers pay only on the cloud; a hybrid
--                business sets it on its <type>.fasolya.com, like its location (business_location), and its shop PC
--                fetches each confirmed payment from the cloud (customer_online_payment).
-- USED BY:       payment_gateway_owner (the cloud function's owner check), save_payment_gateway and
--                record_payment_gateway_test (the cloud function, as fasolya_payments), set_payment_gateway_enabled and
--                get_payment_gateways (the owner's Settings → Business page, Online payments card).
-- RELATIONSHIPS: business.id → business_payment_gateway.id_business   (one-to-many: one row per provider)
--                staff (id_business, id) → business_payment_gateway (id_business, id_staff)   (many-to-one: who changed it last)
--                business_payment_gateway (id_business, id) → customer_online_payment (id_business, id_business_payment_gateway)
--                vault.secrets.id → business_payment_gateway.secret_id   (one-to-one, no foreign key: Vault is Supabase's)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id            (bigint) the row
--   id_business   (bigint) the business whose account it is
--   provider      (varchar 20) 'zaincash', 'qicard' or 'fastpay' (0299)
--   settings      (jsonb) what is not secret, its keys fixed per provider (fn_payment_gateway_settings_ok):
--                   zaincash: {"client_id"}; qicard: {"terminal_id", "username"}
--   secret_id     (uuid) the Vault secret that holds the provider's secret (ZainCash: the client secret)
--   secret_last4  (varchar 4) the secret's last 4 characters, shown as ••••7Pef
--   is_test_mode  (boolean) true: the provider's test server (no real money); false: the live one. True only on the
--                 development project (owner, 2026-12-13): the payment-gateway function saves, checks and uses a test account
--                 nowhere else (testPaymentsAllowed in cloud/functions/payment-gateway/gateway.ts; the database cannot tell
--                 the two projects apart, so the function, the only way in, holds the rule)
--   is_enabled    (boolean) customers may pay this business online with it
--   tested_at     (timestamptz) the last check against the provider (a save, or "Test connection")
--   test_passed   (boolean) whether that check passed: the provider gave a login for these logins
--   id_staff      (bigint) who changed it last: the owner
--   created_at    (timestamptz) first saved
--   updated_at    (timestamptz) last changed
-- TRIGGERS:      trg_payment_gateway_own_secret BEFORE UPDATE OF settings, is_test_mode, secret_id (when the settings or
--                is_test_mode change) → triggers/fn_payment_gateway_own_secret.sql: another account gets its own Vault secret
--                (INVALID_VALUE, 0370). (Replaced 0370: trg_payment_gateway_not_while_paying, 0359, refused another account for
--                an hour after a customer's try began.)
-- FUNCTIONS:     rpc/save_payment_gateway.sql (insert or update), rpc/record_payment_gateway_test.sql,
--                rpc/set_payment_gateway_enabled.sql (update), rpc/get_payment_gateways.sql, rpc/payment_gateway_owner.sql
--                (read), rpc/fn_payment_gateway_settings_ok.sql (the settings check)
-- RULES:
--   PRIMARY KEY (id_business, id), UNIQUE (id): the two-column key every link uses (BUSINESS ISOLATION RULE).
--   UNIQUE (id_business, provider): one account per provider; a new save replaces it (the tries keep their own copy, 0370).
--   UNIQUE (secret_id): one Vault secret belongs to one row, so a business can never point at another's.
--   CHECK provider IN ('zaincash', 'qicard', 'fastpay') (FastPay since 0299, NOT VALID: a wider list breaks no row).
--   CHECK fn_payment_gateway_settings_ok(provider, settings): exactly that provider's keys, each a short string (Qi Card's
--     in plain English letters, digits and signs, 0315: a header and a Basic login carry nothing else).
--     Why in the table: a wrong key would make every payment fail at the customer's checkout (DATABASE IS THE GATE RULE).
--   CHECK secret_last4 is 4 characters.
--   CHECK NOT is_enabled OR test_passed: customers can pay only with logins the provider accepted.
--     Why: an owner who typed one letter wrong would see every customer's payment fail. Example: Riva saves her
--     ZainCash secret with a typo; the check fails and "Customers can pay online" stays off until she fixes it.
--   CHECK NOT test_passed OR tested_at IS NOT NULL.
--   No Log row: in hybrid mode the cloud's Log is read-only (SYNC LOCK GUARD), so id_staff and updated_at are the record
--     of who changed it (P10 list, 04_direct_writes_and_functions.sql), as for business_search_listing.
--   Never deleted: switched off with is_enabled false. A closed business keeps its row.
--   Another account may be saved at any time (owner, 2026-12-18, 0370): each customer's try keeps a copy of the account it
--     is paid into (customer_online_payment.gateway_settings, gateway_secret_id, gateway_is_test_mode) and is asked about
--     with it, so this row says only where new payments go. Another account gets its own Vault secret
--     (trg_payment_gateway_own_secret); the old secret is kept, renamed, for the old account's tries. A new secret alone is
--     the same account, written over the same secret.
--     Why: a try was asked about with this row as it is now, so a try paid into the old account was never found; 0359
--     refused another account for an hour after a try began, while a try is asked about for 24 hours. Example: Sara pays
--     30,000 at 20:25 into FastPay store "riva-old", FastPay's status service is down, and at 21:40 Riva saves "riva-new";
--     her try is still asked at riva-old, and table 4's bill shows it paid.
--   No login reads or writes the table: RLS on, no policy, no grant. The owner reads it through get_payment_gateways.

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
  CONSTRAINT business_payment_gateway_provider_check CHECK (provider IN ('zaincash', 'qicard', 'fastpay')) NOT VALID,
  CONSTRAINT business_payment_gateway_settings_check CHECK (public.fn_payment_gateway_settings_ok(provider, settings)),
  CONSTRAINT business_payment_gateway_last4_check CHECK (pg_catalog.char_length(secret_last4) = 4),
  CONSTRAINT business_payment_gateway_enabled_check CHECK (NOT is_enabled OR test_passed),
  CONSTRAINT business_payment_gateway_tested_check CHECK (NOT test_passed OR tested_at IS NOT NULL)
);
ALTER TABLE public.business_payment_gateway ENABLE ROW LEVEL SECURITY;
