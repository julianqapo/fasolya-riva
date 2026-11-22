-- monthly_business_summary_snapshot:
-- -id
-- -id_business
-- -id_currency
-- -balance
-- -debt
-- -customer_debt
-- -tips
-- -period_month
-- -created_at
-- -updated_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       One frozen summary per business, currency and month, so dashboards and yearly
--                figures load without adding up the whole ledger. Made once, from the ledger rows
--                created before the month boundary, and never changed (Locked Periods).
-- USED BY:       dashboard and reports (read); the monthly snapshot job (writes, MISSED NIGHT RULE).
-- RELATIONSHIPS:
--   currency(id_business, id) → monthly_business_summary_snapshot(id_business, id_currency)
-- FIELDS:
--   id             (bigint) a plain row number; sync needs a column named id
--   id_business    (bigint) the business
--   id_currency    (bigint) the currency
--   balance        (bigint) drawer cash at the month's end
--   debt           (bigint) owed to suppliers at the month's end
--   customer_debt  (bigint) owed by customers at the month's end (base row only)
--   tips           (bigint) tips not yet handed out at the month's end
--   period_month   (date) the 1st day of the month covered, in the business's time zone
--   created_at, updated_at (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_monthly_business_summary_snapshot_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_monthly_business_summary_snapshot_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/make_monthly_snapshots.sql (internal job)
-- RULES:
--   PRIMARY KEY (id_business, id_currency, period_month). Why: a re-run of the job for the same
--     month finds the row instead of adding a second one.
--   CHECK period_month is the 1st of a month.
--   FK to currency ON DELETE RESTRICT. Why: a currency with past snapshots was used, so it can never
--     be deleted anyway; the snapshot must never disappear with it.
--   Never hard-deleted (CLOSED BUSINESS RULE).

CREATE TABLE public.monthly_business_summary_snapshot (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  id_currency   bigint      NOT NULL,
  balance       bigint      NOT NULL,
  debt          bigint      NOT NULL,
  customer_debt bigint      NOT NULL,
  tips          bigint      NOT NULL,
  period_month  date        NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT monthly_business_summary_snapshot_pkey PRIMARY KEY (id_business, id_currency, period_month),
  CONSTRAINT monthly_business_summary_snapshot_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT monthly_business_summary_snapshot_month_check
    CHECK (period_month = pg_catalog.date_trunc('month', period_month)::date)
);
