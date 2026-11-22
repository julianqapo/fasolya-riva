-- menu:
-- -id
-- -id_business
-- -name
-- -is_deleted
-- -deleted_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A section of the business that prints its own tickets: kitchen, bar, shisha, a
--                hotel's room service. Products belong to a section; each section is mapped to a
--                printer (menu_printer).
-- USED BY:       menu page (create_menu, update_menu: 'manage_menu'); place_order_line copies the
--                product's section onto each line (reservation_order.id_menu); the print worker.
-- RELATIONSHIPS:
--   menu(id_business, id) → product(id_business, id_menu), menu_printer(id_business, id_menu),
--     reservation_order(id_business, id_menu)   (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   name         (jsonb) {en, ar, syr, ku}
--   is_deleted   (boolean) true = removed; products and old lines still point to it
--   deleted_at   (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_menu_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_menu_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/create_menu.sql, rpc/update_menu.sql
-- RULES:
--   CHECK name has the four language keys.
--   CHECK deleted_at set exactly when is_deleted.
--   Never hard-deleted (SOFT-DELETE RULE).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| # business menu, for example the restaurant will have (kitchen, bar, ...etc) each one will have its own printer to print the receipts
--| Menu:   (DEFINED IN sql/tables/menu.sql)
--| -id
--| -id_business
--| -name (JSONB {en, ar, syr, ku})   -- e.g. {"en": "Kitchen", "ar": "المطبخ", "syr": "…", "ku": "چێشتخانە"}
--| -is_deleted (boolean, NOT NULL, default false. SOFT-DELETE RULE: products and old order lines
--|             (reservation_order.id_menu) still point to a removed section.)
--| -deleted_at (timestamp, nullable. filled when is_deleted → true)
--|
--| PRIMARY KEY (id_business, id)
--|
--|

CREATE TABLE public.menu (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  name        jsonb       NOT NULL,
  is_deleted  boolean     NOT NULL DEFAULT false,
  deleted_at  timestamptz NULL,
  CONSTRAINT menu_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT menu_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT menu_name_languages_check CHECK (name ?& ARRAY['en', 'ar', 'syr', 'ku']),
  CONSTRAINT menu_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);
