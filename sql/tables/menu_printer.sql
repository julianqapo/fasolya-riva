-- menu_printer:
-- -id
-- -id_business
-- -id_menu
-- -printer_name
-- -id_printer
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Which printer prints which menu section. The local server finds the printers; staff name each one
--                (printer) and give it its sections (PRINTER RULE; CLAUDE.md, Installation and pairing).
-- USED BY:       printers page (set_menu_printer, remove_menu_printer: 'manage_printers'); the
--                local server's print worker.
-- RELATIONSHIPS:
--   menu(id_business, id) → menu_printer(id_business, id_menu)   (one-to-many)
--   printer(id_business, id) → menu_printer(id_business, id_printer)   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id            (bigint) row number
--   id_business   (bigint) the business
--   id_menu       (bigint) the section
--   printer_name  (varchar, always NULL) not used since 0208: it held the printer's IP address, which the router changes;
--                 the printer is id_printer now. The column stays because a schema change never removes one (CLAUDE.md
--                 section 2, Database rules 1).
--   id_printer    (bigint) the printer that prints it
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_menu_printer_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_menu_printer_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/set_menu_printer.sql, rpc/remove_menu_printer.sql, rpc/remove_printer.sql,
--                rpc/list_printers.sql (reads),
--                rpc/fn_print_jobs.sql and rpc/list_print_problems.sql (read: which printers a line prints on)
-- RULES:
--   UNIQUE (id_business, id_menu, id_printer): the same printer is not mapped twice to a section.
--   CHECK (id_printer IS NOT NULL) (0208, NOT VALID: SAFE CONSTRAINT RULE): a section's ticket always goes to a printer.
--   May be hard-deleted any time (SOFT-DELETE RULE). Why safe: nothing points to it.
--   PRIMARY KEY (id_business, id)

CREATE TABLE public.menu_printer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  id_menu      bigint       NOT NULL,
  printer_name varchar(200) NULL,
  id_printer   bigint       NULL,
  CONSTRAINT menu_printer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT menu_printer_menu_key UNIQUE (id_business, id_menu, printer_name),
  CONSTRAINT menu_printer_printer_key UNIQUE (id_business, id_menu, id_printer),
  CONSTRAINT menu_printer_printer_check CHECK (id_printer IS NOT NULL),
  CONSTRAINT menu_printer_printer_fkey FOREIGN KEY (id_business, id_printer)
    REFERENCES public.printer (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT menu_printer_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT
);
