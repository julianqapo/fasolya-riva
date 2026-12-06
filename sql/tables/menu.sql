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
-- USED BY:       menu page (create_menu, update_menu: 'manage_menu'); fn_place_order_line copies the
--                product's section onto each line (reservation_order.id_menu); the print worker.
-- RELATIONSHIPS:
--   menu(id_business, id) → product(id_business, id_menu), menu_printer(id_business, id_menu),
--     reservation_order(id_business, id_menu)   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   id_business  (bigint) the business
--   -name (JSONB {en, ar, syr, ku})   -- e.g. {"en": "Kitchen", "ar": "المطبخ", "syr": "…", "ku": "چێشتخانە"}
--   -is_deleted (boolean, NOT NULL, default false. SOFT-DELETE RULE: removed products and old order lines
--               (reservation_order.id_menu) still point to a removed section; an active product never does,
--               SECTION EMPTY RULE, 0123.)
--   -deleted_at (timestamp, nullable. filled when is_deleted → true)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_menu_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_menu_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_menu_guard  BEFORE INSERT/UPDATE, skips sync pushes → triggers/fn_menu_guard.sql (NAME FILLED RULE: NAME_REQUIRED;
--                   SECTION EMPTY RULE: removed only when no active product is in it, SECTION_NOT_EMPTY; 0123)
-- FUNCTIONS:     rpc/create_menu.sql, rpc/update_menu.sql, rpc/fn_name_filled.sql (the name test), rpc/fn_name_valid.sql (its table rule)
-- RULES:
--   CHECK name has the four language keys; at least one of them filled (NAME FILLED RULE, trg_menu_guard, 0123).
--   CHECK name is exactly en, ar, syr and ku, each a text of at most 120 characters (menu_name_valid_check through
--     fn_name_valid; 0239, NOT VALID: SAFE CONSTRAINT RULE, every older row repaired first). Why: the functions check it
--     since 0193, but a row written past them could save a fifth key, a list or 100,000 characters on every menu screen.
--   A section is removed only when it holds no active product (SECTION EMPTY RULE, trg_menu_guard, 0123). Why: a
--     removed section still holding Beer keeps selling it and printing at its printer, with no section the owner sees.
--   CHECK deleted_at set exactly when is_deleted.
--   # business menu, for example the restaurant will have (kitchen, bar, ...etc) each one will have its own printer to print the receipts
--
--   PRIMARY KEY (id_business, id)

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
  CONSTRAINT menu_name_valid_check CHECK (public.fn_name_valid(name)),
  CONSTRAINT menu_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);
