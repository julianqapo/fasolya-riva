-- product_prep:
-- -id
-- -id_business
-- -id_product
-- -cost
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The cost of ONE unit of a product made in the kitchen (hummus, a burger), typed
--                by hand. fn_place_order_line copies it as the line's cost (price_buy), so profit is
--                right for dishes that have no stock batch.
-- USED BY:       menu page (set_product_prep_cost: 'manage_menu'); fn_place_order_line.
-- RELATIONSHIPS:
--   product(id_business, id) → product_prep(id_business, id_product)   (one-to-one)
--   product_prep(id_business, id) → reservation_order(id_business, id_product_prep)   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_product   (bigint) the prepared product
--   -cost (numeric(19,3), BASE currency. The cost of ONE unit of the product
--          (Product.unit). 0 or more: CHECK (cost >= 0) below.)
--     Why defined this way: "cost" alone did not say per what or in which currency.
--     In the base currency (as product_finish.cost is for a batch with no invoice, made here before 0371).
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_prep_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_prep_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/set_product_prep_cost.sql, rpc/fn_place_order_line.sql (reads)
-- RULES:
--   RLS: read only by the owner, view_reports and manage_menu (COST READ RULE, 0104): the whole row is a cost.
--   CHECK cost >= 0. Why: a negative cost shows profit that does not exist.
--   No name: the product has it (decided 2026-11-22).
--   Never hard-deleted: order lines point to it.
--   # prepared product from raw materials
--
--   PRIMARY KEY (id_business, id)
--   CHECK (cost >= 0)
--     Why: a negative cost makes every sale of the dish show profit that does not exist.
--     Example: hummus costed at -1,500 instead of 1,500; 50 plates at 4,000 show 275,000
--     profit instead of 125,000.
--   UNIQUE (id_business, id_product)
--     one cost row per prepared product; fn_place_order_line reads it as the line's price_buy.
--     Why: with two rows (an old recipe at 1,500 and a new one at 1,800) nothing says which
--     cost a sale uses, so the same dish shows a different profit depending on the row read.

CREATE TABLE public.product_prep (
  id          bigserial NOT NULL,
  id_business bigint    NOT NULL,
  id_product  bigint    NOT NULL,
  cost        numeric(19,3)    NOT NULL,
  CONSTRAINT product_prep_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_prep_product_key UNIQUE (id_business, id_product),
  CONSTRAINT product_prep_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_prep_cost_check CHECK (cost >= 0)
);
