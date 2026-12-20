-- business_subscription:
-- -id
-- -id_business
-- -id_subscription_plan
-- -fee
-- -currency_code
-- -payment_ref
-- -starts_at
-- -expire_at
-- -created_at
-- -reversed_at
-- -reversal_ref
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One row per month a business may use the cloud (SUBSCRIPTION RULE): the free month made at sign-up, then
--                one row per payment, made by record_subscription_payment after the payment provider confirms it. Rows are
--                only ever added; the one change allowed is marking a paid month reversed after a lost chargeback (0121).
--                The latest expire_at of the months not reversed is copied to business.subscribed_until, which the
--                write gate reads.
--                Why a row per month and not one "paid until" field: the rows are the receipts (what was paid, at which
--                price, for which month), and the price history of each business (owner's decision, 2026-11-25).
-- USED BY:       record_subscription_payment (inserts a paid month), reverse_subscription_payment (marks one reversed
--                after a lost chargeback), admin_add_month and admin_reverse_month (a month paid by hand, added or taken
--                back by an admin: SUBSCRIPTION RULE point 9, 0380), register_business (inserts the free month),
--                migration 0114 (a free month for every business that existed before it); the owner's subscription screen
--                (reads its own rows: when the paid time ends, past payments).
-- RELATIONSHIPS: business.id → business_subscription.id_business   (one-to-many)
--                subscription_plan.id → business_subscription.id_subscription_plan   (many-to-one)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                    (bigint) the row
--   id_business           (bigint) the business that may use the cloud during this month
--   id_subscription_plan  (bigint) the plan of this month (the default plan for the free month)
--   fee                   (bigint) what was paid, in cents of currency_code (MONEY IS A NUMBER RULE: the one amount kept in cents), copied from the plan at payment;
--                         0 for the free month
--   currency_code         (char 3) the currency of fee, copied from the plan
--   payment_ref           (varchar 255) the payment provider's own id of the payment (e.g. a Stripe payment id), or
--                         'admin:<request key>' for a month an admin added (0380); NULL only for the free month. Unique: the provider sends its "paid" message again after a timeout,
--                         and a second message for the same payment must never add a second month.
--   starts_at, expire_at  (timestamptz) the month, set by trg_business_subscription_period, never by the caller: when the
--                         business still has paid time, it starts where that time ends; when the paid time is over (or
--                         there is none), it starts now. expire_at is starts_at + 1 calendar month (Postgres: Jan 31 +
--                         1 month = Feb 28; the next month counts from Feb 28, so the business renews on the 28th from
--                         then on: owner's decision 2026-11-25, a few days lost once, never again).
--   created_at            (timestamptz) when it was saved (the payment confirmation, or the sign-up)
--   reversed_at           (timestamptz, may be empty) when the card owner's bank took this payment back and Stripe closed
--                         the dispute as lost (SUBSCRIPTION RULE point 8, 0121). A reversed month gives no paid time.
--                         Set once by reverse_subscription_payment, or by admin_reverse_month for a month an admin added
--                         by mistake (0380); never cleared.
--   reversal_ref          (varchar 255, may be empty) Stripe's id of that dispute ('admin:<the month's id>' when an admin
--                         took it back); unique, so its message arriving twice
--                         reverses once. Set together with reversed_at.
-- TRIGGERS:      trg_business_subscription_period BEFORE INSERT → triggers/fn_business_subscription_period.sql
--                trg_business_subscription_apply AFTER INSERT OR UPDATE OF reversed_at →
--                  triggers/fn_business_subscription_apply.sql
--                trg_business_subscription_immutable BEFORE UPDATE OR DELETE →
--                  triggers/fn_business_subscription_reversal_only.sql (0121; before: fn_raise_immutable)
-- FUNCTIONS:     rpc/record_subscription_payment.sql, rpc/register_business.sql, rpc/reverse_subscription_payment.sql,
--                rpc/admin_add_month.sql, rpc/admin_reverse_month.sql
-- RULES:
--   PRIMARY KEY (id_business, id); FOREIGN KEY (id_business) REFERENCES business (BUSINESS ISOLATION RULE).
--   UNIQUE (payment_ref): one month per payment, also when the provider's message arrives twice.
--   UNIQUE (id_business) WHERE payment_ref IS NULL: one free month per business, ever.
--   CHECK (payment_ref IS NULL) = (fee = 0): only the free month is free, and it has no payment.
--   CHECK expire_at > starts_at.
--   EXCLUDE no two months of one business overlap (btree_gist), among the months not reversed: the months follow one
--     another; with an overlap, a payment would buy days the business already had. A reversed month is left out, so the
--     next payment can start now, inside its old dates (0121).
--   CHECK (reversed_at IS NULL) = (reversal_ref IS NULL), and only a paid month can be reversed (the free month has no
--     payment to take back). UNIQUE (reversal_ref). (0121, NOT VALID: SAFE CONSTRAINT RULE.)
--   Shortcut: a business that paid two months ahead and loses a chargeback on the first keeps the second, so its paid
--     time does not move back; the case needs two months paid ahead plus a chargeback, and costs at most one month.
--   Append-only (fn_raise_immutable): a receipt is never changed or deleted. There are no refunds (SUBSCRIPTION RULE
--     point 8); a bank chargeback cannot end its month yet (pending-issues.md: Chargeback on a subscription payment).
--   Logins never write it (RPC ONLY RULE). The owner, and staff with view_reports, read their own business's rows
--     (FINANCE READ RULE, fn_rls_staff_business_with).

CREATE TABLE public.business_subscription (
  id                    bigserial    NOT NULL,
  id_business           bigint       NOT NULL,
  id_subscription_plan  bigint       NOT NULL,
  fee                   bigint       NOT NULL,
  currency_code         char(3)      NOT NULL,
  payment_ref           varchar(255) NULL,
  starts_at             timestamptz  NOT NULL,
  expire_at             timestamptz  NOT NULL,
  created_at            timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  reversed_at           timestamptz  NULL,
  reversal_ref          varchar(255) NULL,
  CONSTRAINT business_subscription_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_subscription_id_key UNIQUE (id),
  CONSTRAINT business_subscription_payment_ref_key UNIQUE (payment_ref),
  CONSTRAINT business_subscription_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_subscription_plan_fkey FOREIGN KEY (id_subscription_plan)
    REFERENCES public.subscription_plan (id) ON DELETE RESTRICT,
  CONSTRAINT business_subscription_free_check CHECK ((payment_ref IS NULL) = (fee = 0)),
  CONSTRAINT business_subscription_fee_check CHECK (fee >= 0),
  CONSTRAINT business_subscription_currency_check CHECK (currency_code ~ '^[A-Z]{3}$'),
  CONSTRAINT business_subscription_ref_check CHECK (payment_ref IS NULL OR pg_catalog.btrim(payment_ref) <> ''),
  CONSTRAINT business_subscription_period_check CHECK (expire_at > starts_at),
  CONSTRAINT business_subscription_no_overlap
    EXCLUDE USING gist (id_business WITH =, tstzrange(starts_at, expire_at) WITH &&) WHERE (reversed_at IS NULL),
  CONSTRAINT business_subscription_reversal_ref_key UNIQUE (reversal_ref),
  CONSTRAINT business_subscription_reversal_check CHECK ((reversed_at IS NULL) = (reversal_ref IS NULL)
    AND (reversed_at IS NULL OR payment_ref IS NOT NULL) AND pg_catalog.btrim(COALESCE(reversal_ref, 'x')) <> '')
);
CREATE UNIQUE INDEX business_subscription_one_free ON public.business_subscription (id_business) WHERE payment_ref IS NULL;
ALTER TABLE public.business_subscription ENABLE ROW LEVEL SECURITY;
CREATE POLICY business_subscription_staff_read ON public.business_subscription FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports'])));
GRANT SELECT ON public.business_subscription TO authenticated;
