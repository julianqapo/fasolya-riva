-- product_price:
-- -id
-- -id_business
-- -id_product
-- -price
-- -updated_at
-- -updated_by_staff
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The current selling price of each product, one row per product, in the base
--                currency. place_order_line copies it onto the line; the app never sends a price
--                (LINE PRICE RULE).
-- USED BY:       menu page (set_product_price: 'manage_menu'); place_order_line (FOR SHARE); get_menu.
-- RELATIONSHIPS:
--   product(id_business, id) → product_price(id_business, id_product)   (one-to-one)
--   staff(id_business, id) → product_price(id_business, updated_by_staff)
-- FIELDS:
--   id                (bigint) row number (sync addresses rows by id)
--   id_business       (bigint) the business
--   id_product        (bigint) the product
--   price             (bigint) base currency, smallest unit; 0 = free
--   updated_at        (timestamptz)
--   updated_by_staff  (bigint) who set it
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_price_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_price_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_price_history  AFTER INSERT OR UPDATE → triggers/fn_product_price_history.sql
-- FUNCTIONS:     rpc/set_product_price.sql, rpc/place_order_line.sql, rpc/get_menu.sql
-- RULES:
--   UNIQUE (id_business, id_product): one current price per product.
--   CHECK price >= 0. Why: a negative price takes money off a bill with no discount permission.
--   Never hard-deleted.

CREATE TABLE public.product_price (
  id               bigserial   NOT NULL,
  id_business      bigint      NOT NULL,
  id_product       bigint      NOT NULL,
  price            bigint      NOT NULL,
  updated_at       timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_by_staff bigint      NULL,
  CONSTRAINT product_price_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_price_product_key UNIQUE (id_business, id_product),
  CONSTRAINT product_price_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_staff_fkey FOREIGN KEY (id_business, updated_by_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_price_check CHECK (price >= 0)
);
