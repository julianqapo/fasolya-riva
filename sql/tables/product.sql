-- product:
-- -id
-- -id_business
-- -id_menu
-- -name
-- -is_active
-- -is_deleted
-- -deleted_at
-- -unit
-- -item_left
-- -is_prepared
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Everything the business sells or keeps in stock: a dish, a drink, a room night,
--                a shirt, a clinic visit, an ingredient. A finished product (is_prepared = false)
--                has stock in batches (product_finish); a prepared one (made in the kitchen) has
--                a cost row (product_prep) and no stock.
-- USED BY:       menu page (create_product, update_product: 'manage_menu'); place_order_line;
--                stock pages; get_menu (customers).
-- RELATIONSHIPS:
--   menu(id_business, id) → product(id_business, id_menu)   (many-to-one)
--   product(id_business, id) → product_price, product_prep (one-to-one); product_price_history,
--     product_img, product_finish, reservation_order, reservation_order_pending (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_menu      (bigint) the section that prints it
--   name         (jsonb) {en, ar, syr, ku}
--   is_active    (boolean) false = not sold right now (sold out, off today)
--   is_deleted   (boolean) true = removed; old bills still point to it
--   deleted_at   (timestamptz)
--   unit         (product_unit: kg | g | l | ml | piece | portion | tray) every quantity of this
--                product is in this unit
--   item_left    (numeric(14,3)) stock left, all batches (expired ones too, EXPIRED STOCK RULE);
--                written only by its trigger; 0 for a prepared product
--   is_prepared  (boolean) true = made in the kitchen (no stock); false = finished goods
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_lock_fields  BEFORE UPDATE (unit or is_prepared changes) → triggers/fn_product_lock_fields.sql
-- FUNCTIONS:     rpc/create_product.sql, rpc/update_product.sql, rpc/place_order_line.sql (reads),
--                triggers/fn_product_apply_item_left.sql (keeps item_left), rpc/fn_reconcile_fix.sql (nightly recount, run_daily_jobs)
-- RULES:
--   CHECK item_left >= 0: stock never goes below zero (decided 2026-11-22; the same backstop as
--     its batches).
--   CHECK a prepared product has no stock (item_left = 0).
--   CHECK name has the four language keys; deleted_at set exactly when is_deleted.
--   unit and is_prepared never change once it has stock, a cost or a sale (PRODUCT_LOCKED).
--   Never hard-deleted (SOFT-DELETE RULE).

CREATE TABLE public.product (
  id          bigserial     NOT NULL,
  id_business bigint        NOT NULL,
  id_menu     bigint        NOT NULL,
  name        jsonb         NOT NULL,
  is_active   boolean       NOT NULL DEFAULT true,
  is_deleted  boolean       NOT NULL DEFAULT false,
  deleted_at  timestamptz   NULL,
  unit        public.product_unit NOT NULL,
  item_left   numeric(14,3) NOT NULL DEFAULT 0,
  is_prepared boolean       NOT NULL,
  CONSTRAINT product_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_name_languages_check CHECK (name ?& ARRAY['en', 'ar', 'syr', 'ku']),
  CONSTRAINT product_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT product_item_left_check CHECK (item_left >= 0),
  CONSTRAINT product_prepared_no_stock_check CHECK (NOT is_prepared OR item_left = 0)
);
