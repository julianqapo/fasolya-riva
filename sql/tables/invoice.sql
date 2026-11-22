-- invoice:
-- -id
-- -id_business
-- -id_supplier
-- -id_currency
-- -exchange_rate
-- -inv_num
-- -total
-- -total_base
-- -final_total
-- -final_total_base
-- -amount_paid
-- -amount_paid_base
-- -is_paid
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A supplier invoice: the goods received on it (its batches, product_finish), its
--                discount, and what was paid on it. A debt in its own currency (INVOICE
--                SETTLEMENT RULE). Every total is a cache kept by triggers.
-- USED BY:       invoices page (create_invoice: 'receive_stock'; record_invoice_payment:
--                'pay_suppliers'); receive_stock; reports.
-- RELATIONSHIPS:
--   supplier(id_business, id) → invoice(id_business, id_supplier)   (many-to-one)
--   currency(id_business, id) → invoice(id_business, id_currency)   (many-to-one)
--   invoice(id_business, id) → product_finish, invoice_discount (one-to-one), invoice_transaction
--     (id_business, id_invoice)
-- FIELDS:
--   id                (bigint) row number
--   id_business       (bigint) the business
--   id_supplier       (bigint) the supplier; never changes
--   id_currency       (bigint) the invoice's one currency; never changes
--   exchange_rate     (numeric(30,15)) base per 1 invoice unit at creation, from fn_current_rate;
--                     never changes
--   inv_num           (bigint) 1, 2, 3 … per business, set only by fn_invoice_assign_number
--   total             (bigint) invoice currency: the goods' value (batches minus returns)
--   total_base        (bigint) base currency: the goods' stock cost (each batch's cost_base)
--   final_total       (bigint) invoice currency: total after the discount
--   final_total_base  (bigint) base currency: final_total at the invoice's own rate
--   amount_paid       (bigint) invoice currency: what the payments settled
--   amount_paid_base  (bigint) base currency: amount_paid at the invoice's own rate
--   is_paid           (boolean) amount_paid >= final_total; written only by fn_invoice_set_is_paid
--   created_at        (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_invoice_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_invoice_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_invoice_assign_number        BEFORE INSERT → triggers/fn_invoice_assign_number.sql
--   trg_invoice_set_is_paid          BEFORE INSERT OR UPDATE → triggers/fn_invoice_set_is_paid.sql
--   trg_invoice_lock_fields          BEFORE UPDATE (supplier, currency, rate, number) → triggers/fn_invoice_lock_fields.sql
--   trg_invoice_recompute_final_total AFTER UPDATE WHEN total changes → triggers/fn_invoice_recompute_final_total.sql (A)
--   trg_invoice_supplier_summary     AFTER UPDATE WHEN final_total or amount_paid change → triggers/fn_supplier_summary_recompute.sql
-- FUNCTIONS:     rpc/create_invoice.sql, rpc/record_invoice_payment.sql, rpc/receive_stock.sql,
--                rpc/fn_reconcile_fix.sql (nightly recount, run_daily_jobs)
-- RULES:
--   UNIQUE (id_business, inv_num): numbers never repeat in a business.
--   CHECK exchange_rate > 0; all six totals NOT NULL DEFAULT 0. Why: a check against an empty
--     total gets no answer and lets an overpay through.
--   Supplier, currency, rate and number never change (INVOICE_LOCKED).
--   Never hard-deleted (SOFT-DELETE RULE).

CREATE TABLE public.invoice (
  id               bigserial      NOT NULL,
  id_business      bigint         NOT NULL,
  id_supplier      bigint         NOT NULL,
  id_currency      bigint         NOT NULL,
  exchange_rate    numeric(30,15) NOT NULL,
  inv_num          bigint         NOT NULL,
  total            bigint         NOT NULL DEFAULT 0,
  total_base       bigint         NOT NULL DEFAULT 0,
  final_total      bigint         NOT NULL DEFAULT 0,
  final_total_base bigint         NOT NULL DEFAULT 0,
  amount_paid      bigint         NOT NULL DEFAULT 0,
  amount_paid_base bigint         NOT NULL DEFAULT 0,
  is_paid          boolean        NOT NULL DEFAULT true,
  created_at       timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT invoice_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_number_key UNIQUE (id_business, inv_num),
  CONSTRAINT invoice_supplier_fkey FOREIGN KEY (id_business, id_supplier)
    REFERENCES public.supplier (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_rate_check CHECK (exchange_rate > 0)
);

CREATE INDEX invoice_supplier_idx ON public.invoice (id_business, id_supplier, id_currency);
