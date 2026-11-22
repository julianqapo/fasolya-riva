-- menu_printer:
-- -id
-- -id_business
-- -id_menu
-- -printer_name
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Which printer prints which menu section. The local server lists the printers it
--                finds; staff assign each one to a section (CLAUDE.md, Installation and pairing).
-- USED BY:       printers page (set_menu_printer, remove_menu_printer: 'manage_printers'); the
--                local server's print worker.
-- RELATIONSHIPS:
--   menu(id_business, id) → menu_printer(id_business, id_menu)   (one-to-many)
-- FIELDS:
--   id            (bigint) row number
--   id_business   (bigint) the business
--   id_menu       (bigint) the section
--   printer_name  (varchar(200)) the name the local server uses for the printer
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_menu_printer_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_menu_printer_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/set_menu_printer.sql, rpc/remove_menu_printer.sql
-- RULES:
--   UNIQUE (id_business, id_menu, printer_name): the same printer is not mapped twice to a section.
--   May be hard-deleted any time (SOFT-DELETE RULE). Why safe: nothing points to it.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| menu_printer:   (DEFINED IN sql/tables/menu_printer.sql)
--| -id
--| -id_business
--| -id_menu
--| -printer_name (some value to identify the printer, so it prints everything to that section)
--|
--|
--| PRIMARY KEY (id_business, id)

CREATE TABLE public.menu_printer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  id_menu      bigint       NOT NULL,
  printer_name varchar(200) NOT NULL,
  CONSTRAINT menu_printer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT menu_printer_menu_key UNIQUE (id_business, id_menu, printer_name),
  CONSTRAINT menu_printer_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT
);
