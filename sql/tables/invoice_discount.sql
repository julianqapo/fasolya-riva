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
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_invoice   (bigint) the invoice
--   type         (discount_type: amount | percent)
--   value        (bigint) amount: invoice-currency units off; percent: 1–100
--   created_at   (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_invoice_discount_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_invoice_discount_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_invoice_discount_recompute  AFTER INSERT OR UPDATE OR DELETE → triggers/fn_invoice_recompute_final_total.sql (B)
-- FUNCTIONS:     rpc/set_discount.sql, rpc/remove_discount.sql
-- RULES:
--   UNIQUE (id_business, id_invoice): no stacking.
--   CHECK value > 0, and 1–100 for a percent.
--   May be hard-deleted any time (SOFT-DELETE RULE, decided 2026-11-22): the invoice's final_total
--     is recomputed at once, and the overpay check still applies.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| invoice_discount:   (DEFINED IN sql/tables/invoice_discount.sql)
--| -id
--| -id_business
--| -id_invoice
--| -type (ENUM: 'amount', 'percent')
--|     amount = take this many INVOICE-currency units off
--|     percent = take this % off
--| -value (bigint, never 0. INVOICE currency — same unit as Invoice.total.
--|         If type is percent, it must be between 1 and 100)
--| -created_at
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business, id_invoice)         # only one discount per invoice
--| CHECK (type = 'amount' OR (type = 'percent' AND value BETWEEN 1 AND 100))
--| CHECK (value > 0)
--|
--|
--|

CREATE TABLE public.invoice_discount (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  id_invoice  bigint      NOT NULL,
  type        public.discount_type NOT NULL,
  value       bigint      NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT invoice_discount_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_discount_invoice_key UNIQUE (id_business, id_invoice),
  CONSTRAINT invoice_discount_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_discount_value_check CHECK (value > 0 AND (type = 'amount' OR value <= 100))
);
