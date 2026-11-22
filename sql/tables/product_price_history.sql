-- product_price_history:
-- -id
-- -id_business
-- -id_product
-- -price
-- -id_staff
-- -changed_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Every price a product ever had, in order. Append-only audit trail of product_price.
-- USED BY:       reports ("price on a date"); written only by its trigger.
-- RELATIONSHIPS:
--   product(id_business, id) → product_price_history(id_business, id_product)   (one-to-many)
--   staff(id_business, id) → product_price_history(id_business, id_staff)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_product   (bigint) the product
--   -price (BASE currency, smallest unit. 0 or more: a copy of product_price.price)
--     Type: bigint.
--   -id_staff (nullable. who changed it; NULL for system-triggered changes)
--     Type: bigint.
--   -changed_at (timestamp)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_price_history_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_price_history_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_price_history_immutable  BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     triggers/fn_product_price_history.sql (the only writer)
-- RULES:
--   PRIMARY KEY (id_business, id)
--   CHECK (price >= 0)   -- same rule as product_price, so the history can never hold what the price cannot
--
--   UPDATE and DELETE are blocked by trg_product_price_history_immutable → fn_raise_immutable.
--
--   Trigger on product_price (INSERT or UPDATE):
--     INSERT INTO product_price_history (id_business, id_product, price, id_staff, changed_at)
--     VALUES (NEW.id_business, NEW.id_product, NEW.price, NEW.updated_by_staff, now())

CREATE TABLE public.product_price_history (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  id_product  bigint      NOT NULL,
  price       bigint      NOT NULL,
  id_staff    bigint      NULL,
  changed_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT product_price_history_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_price_history_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_history_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_price_history_price_check CHECK (price >= 0)
);

CREATE INDEX product_price_history_lookup_idx
  ON public.product_price_history (id_business, id_product, changed_at);
