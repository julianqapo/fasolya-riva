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
-- TRIGGERS:      trg_payment_gateway_not_while_paying BEFORE UPDATE OF settings, is_test_mode →
--                triggers/fn_payment_gateway_not_while_paying.sql: another account (settings, or test and live) is refused
--                while a try of this one is pending and under an hour old (PAYMENTS_IN_PROGRESS, 0359)
-- FUNCTIONS:     rpc/save_payment_gateway.sql (insert or update), rpc/record_payment_gateway_test.sql,
--                rpc/set_payment_gateway_enabled.sql (update), rpc/get_payment_gateways.sql, rpc/payment_gateway_owner.sql
--                (read), rpc/fn_payment_gateway_settings_ok.sql (the settings check)
-- RULES:
--   PRIMARY KEY (id_business, id), UNIQUE (id): the two-column key every link uses (BUSINESS ISOLATION RULE).
--   UNIQUE (id_business, provider): one account per provider; a new save replaces it.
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
--   Another account only once no customer may still be paying into this one (trg_payment_gateway_not_while_paying, 0359):
--     a try pending and under an hour old (customer_online_payment.status, created_at) refuses a change of settings or
--     is_test_mode; a new secret alone is the same account and always saved.
--     Why: a try is always asked about with the account as it is now, so a try paid into the old one was never found.
--     Example: Sara is paying 40,000 on FastPay order fasolya7x812 of store "riva-old" when Riva saves "riva-new"; the
--     payment reached no bill and no Corrections, and table 4 paid again.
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
