-- product_prep:
-- -id
-- -id_business
-- -id_product
-- -cost
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The cost of ONE unit of a product made in the kitchen (hummus, a burger), typed
--                by hand. place_order_line copies it as the line's cost (price_buy), so profit is
--                right for dishes that have no stock batch.
-- USED BY:       menu page (set_product_prep_cost: 'manage_menu'); place_order_line.
-- RELATIONSHIPS:
--   product(id_business, id) → product_prep(id_business, id_product)   (one-to-one)
--   product_prep(id_business, id) → reservation_order(id_business, id_product_prep)   (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_product   (bigint) the prepared product
--   cost         (bigint) base currency, smallest unit, per one Product.unit
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_prep_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_prep_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/set_product_prep_cost.sql, rpc/place_order_line.sql (reads)
-- RULES:
--   UNIQUE (id_business, id_product): one cost per prepared product.
--   CHECK cost >= 0. Why: a negative cost shows profit that does not exist.
--   No name: the product has it (decided 2026-11-22).
--   Never hard-deleted: order lines point to it.

CREATE TABLE public.product_prep (
  id          bigserial NOT NULL,
  id_business bigint    NOT NULL,
  id_product  bigint    NOT NULL,
  cost        bigint    NOT NULL,
  CONSTRAINT product_prep_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_prep_product_key UNIQUE (id_business, id_product),
  CONSTRAINT product_prep_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_prep_cost_check CHECK (cost >= 0)
);
