-- printer:
-- -id
-- -id_business
-- -hardware_id
-- -name
-- -paper_mm
-- -prints_bills
-- -print_cancelled
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The business's receipt printers (PRINTER RULE): each with the name staff gave it, its paper width and the
--                number it keeps from the factory, so the shop PC always knows which printer is which. Stored in the database
--                and not on the PC, so a new PC prints as soon as the owner approves it. Example: Riva's mini-PC breaks; the
--                new one finds the same two printers by their numbers, and the kitchen's tickets come out in the kitchen.
-- USED BY:       printers page (list_printers, set_printer, remove_printer: 'manage_printers'); the local server's print
--                worker (fn_print_jobs, fn_bill_prints).
-- RELATIONSHIPS:
--   business(id) → printer(id_business)   (one-to-many)
--   printer(id_business, id) → menu_printer(id_business, id_printer)   (one-to-many: the sections it prints)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id            (bigint) row number
--   id_business   (bigint) the business
--   hardware_id   (text) what never changes about it, as the shop PC reads it (shop-pc/server/src/printing/printers.ts):
--                 "net:00:11:62:aa:bb:cc" a network printer's factory number (its MAC address); "usb:04b8:0202:X5ZK001" a USB
--                 printer's maker, model and serial number, or "usb:0416:5011-1-1.3", the USB port it is in when it has no serial
--                 number. Never its IP address. Why: the router gives a printer another
--                 address whenever it likes (a power cut, a new router), and then the kitchen's tickets would go nowhere, or
--                 to the bar.
--   name          (text) what staff call it: "Kitchen"
--   paper_mm      (smallint) its paper's width: 80 (most receipt printers) or 58 (the small ones)
--   prints_bills  (boolean, default false, 0241) the bills printer (BILL PRINT RULE): it prints the bill when someone asks
--                 for it, and the receipt when the bill closes. At most one per business (printer_bills_key).
--   print_cancelled (boolean, default true, 0337) prints a "cancelled" ticket for a dish cancelled after its ticket printed
--                 (CANCEL TICKET RULE). One switch on the Printers page for the whole business sets it on every printer at
--                 once (set_print_cancelled), and a printer named later takes the business's choice (set_printer). Why on the
--                 printer and not the business: the printer is synced, so a hybrid PC's choice reaches the cloud's printing
--                 too; the business row is not.
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_printer_mirror_guard    BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud copy of a hybrid
--                               business is read-only, SYNC LOCK GUARD)
--   trg_printer_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/set_printer.sql, rpc/remove_printer.sql, rpc/set_menu_printer.sql, rpc/list_printers.sql,
--                rpc/set_print_cancelled.sql (print_cancelled), rpc/fn_print_jobs.sql, rpc/fn_bill_prints.sql, rpc/print_bill_again.sql,
--                rpc/list_print_problems.sql (read); triggers/fn_reservation_order_cancel_ticket.sql (reads print_cancelled);
--                triggers/fn_reservation_print_wait.sql (reads prints_bills)
-- RULES:
--   UNIQUE (id_business, hardware_id): one printer is one row, however often two tablets save it.
--   UNIQUE (id_business, lower(name)): two printers never share a name, capitals ignored. Why: with two "Kitchen", nobody can
--     tell which one they are giving the grills to.
--   CHECKs: a hardware id in the shape above; a name with something in it; paper of 58 or 80 mm (the two widths receipt
--     printers have). Why: a ticket drawn for 80 mm on 58 mm paper loses a third of every line.
--   UNIQUE (id_business) WHERE prints_bills (printer_bills_key, 0241): one bills printer per business. Why: a bill printed
--     on two printers at once is two papers for one table; set_printer moves the job from the old one to the new one.
--   May be hard-deleted any time ("Forget it", SOFT-DELETE RULE), with its menu_printer rows first (the foreign key refuses
--     it otherwise). Why safe: a setting; no bill or ticket points to it, and the shop PC finds the printer again.
--   No login reads it directly: list_printers answers it. Row security is on with no policy.
--   PRIMARY KEY (id_business, id)

CREATE TABLE public.printer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  hardware_id  varchar(100) NOT NULL,
  name         varchar(60)  NOT NULL,
  paper_mm     smallint     NOT NULL DEFAULT 80,
  prints_bills boolean      NOT NULL DEFAULT false,   -- 0241: the bills printer (BILL PRINT RULE)
  print_cancelled boolean  NOT NULL DEFAULT true,    -- 0337: CANCEL TICKET RULE
  CONSTRAINT printer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT printer_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT printer_hardware_key UNIQUE (id_business, hardware_id),
  CONSTRAINT printer_hardware_check CHECK (hardware_id ~ '^(net|usb):[A-Za-z0-9._:-]+$'),
  CONSTRAINT printer_name_check CHECK (name = pg_catalog.btrim(name) AND name <> ''),
  CONSTRAINT printer_paper_check CHECK (paper_mm IN (58, 80))
);
CREATE UNIQUE INDEX printer_name_key ON public.printer (id_business, pg_catalog.lower(name));
CREATE UNIQUE INDEX printer_bills_key ON public.printer (id_business) WHERE prints_bills;   -- 0241: one bills printer
