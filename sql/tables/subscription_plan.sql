-- subscription_plan:
-- -id
-- -name
-- -fee
-- -currency_code
-- -is_default
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The plans a business can pay for on the cloud, with their monthly price (SUBSCRIPTION RULE). Today one
--                plan, 'regular': 15 US dollars a month (fee 1500, USD; 0115, owner's decision 2026-11-25). Read
--                only: no login and no function writes it; a new plan or a new price comes only as a numbered migration
--                (SQL FIRST RULE). Each payment row copies the plan and the price it was paid at
--                (business_subscription.fee), so a price change never rewrites what someone already paid, and that table
--                is the price history (no separate history table: owner's decision, 2026-11-25).
--                Why plans at all: later a plan may open or close features; every paid row already names its plan, so a
--                limit is one check in fn_require_subscription, with nothing to change in the old rows.
-- USED BY:       record_subscription_payment (reads the price), register_business (the default plan for the free month),
--                the owner's subscription screen (reads the price).
-- RELATIONSHIPS: subscription_plan.id → business_subscription.id_subscription_plan   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id             (bigint) the plan
--   name           (varchar 40) the plan's fixed name, e.g. 'regular'; the apps translate it. Unique.
--   fee            (bigint) the price of one month, in cents of currency_code: the one amount kept in cents
--                  (MONEY IS A NUMBER RULE), because the payment provider counts it that way and no person types it
--   currency_code  (char 3) the ISO code of the price, e.g. 'USD'. A global price, so not a business's own currency row.
--   is_default     (boolean) the plan a new business gets its free month on (exactly one plan)
--   created_at     (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/record_subscription_payment.sql, rpc/register_business.sql (read)
-- RULES:
--   UNIQUE (name): one row per plan name (owner's decision: no two plans with one name).
--   UNIQUE (is_default) WHERE is_default: exactly one default plan, so the free month always knows its plan.
--   CHECK fee > 0: a plan with no price would let a "payment" of 0 add a month.
--   CHECK currency_code is 3 capital letters (ISO 4217).
--   No id_business: one price list for every business (BUSINESS ISOLATION RULE, NO ID_BUSINESS line).
--   Read by every login (prices are not secret; the subscription screen shows them); written by nobody but migrations.
--   Never deleted: payment rows point to it.

CREATE TABLE public.subscription_plan (
  id            bigserial   NOT NULL,
  name          varchar(40) NOT NULL,
  fee           bigint      NOT NULL,
  currency_code char(3)     NOT NULL,
  is_default    boolean     NOT NULL DEFAULT false,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT subscription_plan_pkey PRIMARY KEY (id),
  CONSTRAINT subscription_plan_name_key UNIQUE (name),
  CONSTRAINT subscription_plan_fee_check CHECK (fee > 0),
  CONSTRAINT subscription_plan_currency_check CHECK (currency_code ~ '^[A-Z]{3}$'),
  CONSTRAINT subscription_plan_name_check CHECK (name ~ '^[a-z][a-z0-9_]{1,39}$')
);
CREATE UNIQUE INDEX subscription_plan_one_default ON public.subscription_plan (is_default) WHERE is_default;
ALTER TABLE public.subscription_plan ENABLE ROW LEVEL SECURITY;
CREATE POLICY subscription_plan_read ON public.subscription_plan FOR SELECT TO authenticated USING (true);
GRANT SELECT ON public.subscription_plan TO authenticated;
