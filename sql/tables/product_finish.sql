-- product_finish:
-- -id
-- -id_business
-- -id_product
-- -source
-- -id_invoice
-- -quantity
-- -item_left
-- -cost
-- -cost_base
-- -expiry_date
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       One stock batch of a finished product: bought from a supplier on an invoice
--                ('purchase') or made in-house ('production'). Sales take from batches in FEFO /
--                FIFO order; every unit that leaves gets a movement row saying why.
-- USED BY:       stock pages (receive_stock, correct_batch: 'receive_stock'; damage, write-off,
--                consumption, return: 'stock_loss'); place_order_line (FEFO, FOR UPDATE).
-- RELATIONSHIPS:
--   product(id_business, id) → product_finish(id_business, id_product)   (one-to-many)
--   invoice(id_business, id) → product_finish(id_business, id_invoice)   (one-to-many)
--   product_finish(id_business, id) → product_finish_movement, reservation_order
--     (id_business, id_product_finish)   (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_product   (bigint) the product; never changes
--   source       (batch_source: purchase | production); never changes
--   id_invoice   (bigint) required for 'purchase', NULL for 'production'; never changes
--   quantity     (numeric(14,3)) batch size in Product.unit; changed only by correct_batch
--   item_left    (numeric(14,3)) quantity minus its movements; written only by its triggers
--   cost         (bigint) per unit: invoice currency (purchase) or base (production); changed
--                only by correct_batch
--   cost_base    (bigint) per unit in base currency, set by fn_product_finish_set_cost_base
--   expiry_date  (date) may be corrected; changes which batch sells first, never the count
--   created_at   (timestamptz) FIFO order for batches without an expiry date
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_finish_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_finish_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_finish_init_item_left_insert / _update  BEFORE INSERT / BEFORE UPDATE OF quantity
--                                       → triggers/fn_product_finish_init_item_left.sql
--   trg_product_finish_set_cost_base_insert / _update   BEFORE INSERT / BEFORE UPDATE OF cost
--                                       → triggers/fn_product_finish_set_cost_base.sql
--   trg_product_finish_lock_fields      BEFORE UPDATE → triggers/fn_product_finish_lock_fields.sql
--   trg_product_finish_block_delete     BEFORE DELETE → triggers/fn_product_finish_block_delete.sql
--   trg_product_finish_item_left_insert / _delete / _update  AFTER … → triggers/fn_product_apply_item_left.sql
--   trg_product_finish_invoice_insert / _delete / _update     AFTER … → triggers/fn_invoice_apply_stock.sql (A, C)
-- FUNCTIONS:     rpc/receive_stock.sql, rpc/correct_batch.sql, rpc/delete_unused_batch.sql,
--                rpc/place_order_line.sql, rpc/record_damage.sql (and the other stock functions)
-- RULES:
--   CHECK purchase ⇔ id_invoice set.
--   CHECK quantity > 0, item_left >= 0 (stock never below zero), cost >= 0.
--   May be hard-deleted only while it has no movement (a typing mistake; SOFT-DELETE RULE).
--   INDEX for FEFO: (id_business, id_product, expiry_date, created_at, id).

CREATE TABLE public.product_finish (
  id          bigserial     NOT NULL,
  id_business bigint        NOT NULL,
  id_product  bigint        NOT NULL,
  source      public.batch_source NOT NULL,
  id_invoice  bigint        NULL,
  quantity    numeric(14,3) NOT NULL,
  item_left   numeric(14,3) NOT NULL,
  cost        bigint        NOT NULL,
  cost_base   bigint        NOT NULL,
  expiry_date date          NULL,
  created_at  timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT product_finish_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_finish_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_source_check CHECK ((source = 'purchase') = (id_invoice IS NOT NULL)),
  CONSTRAINT product_finish_quantity_check CHECK (quantity > 0),
  CONSTRAINT product_finish_item_left_check CHECK (item_left >= 0),
  CONSTRAINT product_finish_cost_check CHECK (cost >= 0)
);

CREATE INDEX product_finish_fefo_idx
  ON public.product_finish (id_business, id_product, expiry_date, created_at, id);
CREATE INDEX product_finish_invoice_idx ON public.product_finish (id_business, id_invoice);
