-- invoice_discount:
-- -id
-- -id_business
-- -id_invoice
-- -type
-- -value
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The one discount a supplier gave on an invoice, by amount or percent
--                (DISCOUNT CALCULATION). Changing it recomputes the invoice's final_total.
-- USED BY:       invoices page (set_discount / remove_discount on an invoice: 'receive_stock').
-- RELATIONSHIPS: invoice(id_business, id) → invoice_discount(id_business, id_invoice)   (one-to-one)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_invoice   (bigint) the invoice
--   -type (ENUM: 'amount', 'percent')
--       amount = take this many INVOICE-currency units off
--       percent = take this % off
--   -value (numeric(19,3), never 0. INVOICE currency — same unit as Invoice.total.
--           If type is percent, it is more than 0 and at most 100, decimals allowed)
--   created_at   (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_invoice_discount_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_invoice_discount_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_invoice_discount_supplier_removed  BEFORE INSERT/UPDATE/DELETE, skips sync pushes
--                               → triggers/fn_removed_supplier_stock_frozen.sql (SUPPLIER_REMOVED, 0348)
--   trg_invoice_discount_recompute  AFTER INSERT OR UPDATE OR DELETE → triggers/fn_invoice_recompute_final_total.sql (B)
-- FUNCTIONS:     rpc/set_discount.sql, rpc/remove_discount.sql
-- RULES:
--   May be hard-deleted any time (SOFT-DELETE RULE, decided 2026-11-22): the invoice's final_total
--     is recomputed at once, and the overpay check still applies.
--   PRIMARY KEY (id_business, id)
--   UNIQUE (id_business, id_invoice)         # only one discount per invoice
--   CHECK (value > 0 AND (type = 'amount' OR value <= 100))   # a percent may have decimals: 12.5 is 12.5% (MONEY IS A NUMBER RULE)

CREATE TABLE public.invoice_discount (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  id_invoice  bigint      NOT NULL,
  type        public.discount_type NOT NULL,
  value       numeric(19,3)      NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT invoice_discount_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_discount_invoice_key UNIQUE (id_business, id_invoice),
  CONSTRAINT invoice_discount_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_discount_value_check CHECK (value > 0 AND (type = 'amount' OR value <= 100))
);
