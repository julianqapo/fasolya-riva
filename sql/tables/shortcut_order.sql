-- shortcut_order:
-- -id
-- -id_business
-- -shortcut
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Saved quick notes for order lines ("no onion", "extra salt", "to go"), so staff
--                tap instead of typing.
-- USED BY:       order screen (read); settings (add_shortcut_order, remove_shortcut_order: 'manage_menu').
-- RELATIONSHIPS: business(id) → shortcut_order(id_business)   (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   shortcut     (varchar(100)) the note text
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_shortcut_order_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_shortcut_order_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/add_shortcut_order.sql, rpc/remove_shortcut_order.sql
-- RULES:
--   UNIQUE (id_business, shortcut).
--   May be hard-deleted any time (SOFT-DELETE RULE): nothing points to it.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| shortcut_order:   (DEFINED IN sql/tables/shortcut_order.sql)
--| -id
--| -id_business
--| -shortcut (this field will be used to write fast notes on the orders, for example (extra salt, no onion, to go, ..etc). Will save time to type this long and most used words on a daily basis.)
--|
--|
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business, shortcut)
--|

CREATE TABLE public.shortcut_order (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  shortcut    varchar(100) NOT NULL,
  CONSTRAINT shortcut_order_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT shortcut_order_key UNIQUE (id_business, shortcut),
  CONSTRAINT shortcut_order_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);
