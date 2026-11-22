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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| product_price: (current price, ONE row per product — fast lookup, no sorting):   (DEFINED IN sql/tables/product_price.sql)
--| -id
--| -id_business
--| -id_product
--| -price (BASE currency, smallest unit. 0 or more, never negative: CHECK below)
--| -updated_at
--| -updated_by_staff (nullable. who set the current price)
--|
--| PRIMARY KEY (id_business, id)
--| CHECK (price >= 0)
--|   -- Why: a negative price makes a dish that takes money off the bill with no discount, no
--|   -- discount permission and no discount in the reports. Example: "Special" saved at -20,000
--|   -- (a stray minus sign, or on purpose); a waiter adds it to a 65,000 bill, the bill shows
--|   -- 45,000, the customer pays 65,000 cash and 20,000 goes missing; alone on an empty bill,
--|   -- closing it pays 20,000 "back" from the drawer to nobody. 0 stays allowed for free items
--|   -- (water, bread).
--| UNIQUE (id_business, id_product)
--|   -- "one current price per product" is a UNIQUE constraint, not the PK.
--|   -- The PK uses `id` because the sync pipeline addresses rows by
--|   -- (id_business, id) — a composite (id_business, id_product) PK would
--|   -- make the row unaddressable by sync_queue and fn_push_to_cloud.
--|   -- The business rule (one price per product) is preserved by the
--|   -- UNIQUE constraint, which is what "fast lookup, no sorting" needs.
--|
--| Rules:
--|   - product_price holds exactly one row per product: the current selling price.
--|   - product_price_history is the immutable audit trail — never edit or delete.
--|   - Every INSERT or UPDATE on product_price fires a trigger that appends a
--|     row to product_price_history.
--|   - To get price on a date:
--|       SELECT price FROM product_price_history
--|       WHERE id_business=? AND id_product=? AND changed_at <= ?
--|       ORDER BY changed_at DESC LIMIT 1
--|   - place_order_line reads the current price with FOR SHARE and copies it into
--|     reservation_order.price_sell (LINE PRICE RULE); an old bill keeps the price it was sold at.
--|   - To get current price:
--|       SELECT price FROM product_price WHERE id_business=? AND id_product=?
--|     (single row, no ORDER BY, no LIMIT — cannot go wrong)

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
