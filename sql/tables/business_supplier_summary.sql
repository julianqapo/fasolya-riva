-- business_supplier_summary:
-- -id
-- -id_business
-- -id_supplier
-- -id_currency
-- -total_due
-- -total_due_base
--
-- EXISTS ON:     both, synced
-- PURPOSE:       What the business still owes each supplier, per currency. A cache of the
--                invoices (fn_supplier_summary_recompute); negative = the supplier owes us.
-- USED BY:       suppliers page and reports (read); business_summary.debt sums total_due.
-- RELATIONSHIPS:
--   supplier(id_business, id) → business_supplier_summary(id_business, id_supplier)
--   currency(id_business, id) → business_supplier_summary(id_business, id_currency)
-- FIELDS:
--   id              (bigint) row number
--   id_business     (bigint) the business
--   id_supplier     (bigint) the supplier
--   id_currency     (bigint) the invoices' currency
--   total_due       (bigint) still owed, in that currency (INVOICE SETTLEMENT RULE)
--   total_due_base  (bigint) the same in base currency, each invoice at its own rate (reports)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_business_supplier_summary_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_business_supplier_summary_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   fn_business_summary_recompute (trigger A)  AFTER UPDATE WHEN total_due changes → triggers/fn_business_summary_recompute.sql
-- FUNCTIONS:     triggers/fn_supplier_summary_recompute.sql (writes), triggers/fn_currency_create_summaries.sql
--                and triggers/fn_supplier_create_business_supplier_summary.sql (create rows),
--                rpc/fn_reconcile_fix.sql (nightly recount, run_daily_jobs)
-- RULES:
--   UNIQUE (id_business, id_supplier, id_currency).
--   Both totals NOT NULL DEFAULT 0 (the creating triggers fill only total_due).
--   FK to currency ON DELETE CASCADE (design notes): an all-zero row goes with a deleted currency;
--     trg_currency_guard_delete refuses while total_due is not 0.
--   Written only by its triggers and the nightly check.

CREATE TABLE public.business_supplier_summary (
  id             bigserial NOT NULL,
  id_business    bigint    NOT NULL,
  id_supplier    bigint    NOT NULL,
  id_currency    bigint    NOT NULL,
  total_due      bigint    NOT NULL DEFAULT 0,
  total_due_base bigint    NOT NULL DEFAULT 0,
  CONSTRAINT business_supplier_summary_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_supplier_summary_key UNIQUE (id_business, id_supplier, id_currency),
  CONSTRAINT business_supplier_summary_supplier_fkey FOREIGN KEY (id_business, id_supplier)
    REFERENCES public.supplier (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT business_supplier_summary_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE CASCADE
);
