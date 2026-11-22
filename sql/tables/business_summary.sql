-- business_summary:
-- -id
-- -id_business
-- -id_currency
-- -balance
-- -tips
-- -debt
-- -customer_debt
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Running totals of one business per currency: the cash in the drawer, tip money
--                not yet handed out, what is owed to suppliers, and (on the base row) what
--                customers owe. A cache: the truth is the four money ledgers; the nightly
--                nightly recount (fn_reconcile_fix) rebuilds it.
-- USED BY:       dashboard and drawer screens (read); fn_business_summary_recompute (the only
--                writer besides the nightly check); the drawer guard (no cash below 0).
-- RELATIONSHIPS:
--   currency(id_business, id) → business_summary(id_business, id_currency)   (one-to-one)
-- FIELDS:
--   id             (bigint) a plain row number; sync needs a column named id
--   id_business    (bigint) the business
--   id_currency    (bigint) the currency of this row
--   balance        (bigint) cash in the drawer in this currency, smallest unit: cash rows only
--                  (PAYMENT METHOD RULE)
--   tips           (bigint) tip money not yet handed to staff, this currency (TIP RULE)
--   debt           (bigint) owed to suppliers in this currency (sum of business_supplier_summary.total_due)
--   customer_debt  (bigint) base currency, base row only (0 elsewhere): what customers owe
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_business_summary_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_business_summary_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_business_summary_no_negative_balance  BEFORE UPDATE → triggers/fn_business_summary_no_negative_balance.sql
--   trg_business_summary_no_negative_tips     BEFORE UPDATE → triggers/fn_business_summary_no_negative_tips.sql
-- FUNCTIONS:     triggers/fn_business_summary_recompute.sql (adds each new ledger row's delta),
--                triggers/fn_currency_create_summaries.sql (creates the row), rpc/fn_reconcile_fix.sql (nightly recount, run_daily_jobs)
-- RULES:
--   PRIMARY KEY (id_business, id_currency): one row per currency (sync addresses it by this key,
--     PRIMARY KEY RULE FOR SYNC point 3).
--   FK to currency ON DELETE CASCADE (design notes): deleting an unused currency removes its
--     all-zero row; trg_currency_guard_delete refuses the delete while any total is not 0.
--   Never written by the app or a function directly; only its triggers and the nightly check.
--   The drawer cannot go below 0, except when the nightly check writes the true value.
--   Tips never go below 0 (TIPS_EXCEEDED).

CREATE TABLE public.business_summary (
  id            bigserial NOT NULL,
  id_business   bigint    NOT NULL,
  id_currency   bigint    NOT NULL,
  balance       bigint    NOT NULL DEFAULT 0,
  tips          bigint    NOT NULL DEFAULT 0,
  debt          bigint    NOT NULL DEFAULT 0,
  customer_debt bigint    NOT NULL DEFAULT 0,
  CONSTRAINT business_summary_pkey PRIMARY KEY (id_business, id_currency),
  CONSTRAINT business_summary_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE CASCADE
);
