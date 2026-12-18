-- reservation_order:
-- -id
-- -id_business
-- -id_reservation
-- -id_product
-- -quantity
-- -price_buy
-- -price_sell
-- -note
-- -customer_number
-- -id_staff
-- -id_customer
-- -id_product_prep
-- -id_product_finish
-- -parent_order_id
-- -is_printed
-- -is_cancel_printed
-- -id_menu
-- -is_done
-- -is_deleted
-- -deleted_at
-- -is_wasted
-- -deleted_by_staff
-- -id_reservation_order_pending
-- -id_reservation_gift_receiver
-- -created_at
-- -updated_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A line on a bill: a dish, a drink, a room night, a shirt. A line split over two
--                stock batches is two rows, the first the parent (SPLIT-PRINTING RULE). Prices
--                are set by fn_place_order_line, never by the app (LINE PRICE RULE). A cancelled
--                line stays, marked is_deleted.
-- USED BY:       order screens (send_order: 'take_orders', through fn_place_order_line; cancel_order_line:
--                'cancel_order_line'), approve_online_order, return_items, the print worker,
--                kitchen screens (is_done), get_my_bill.
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_order(id_business, id_reservation)
--   product, product_prep, product_finish, menu, staff (id_business, id_x)
--   reservation_order(id_business, id) → reservation_order(id_business, parent_order_id) (split children)
--   reservation(id_business, id) → reservation_order(id_business, id_reservation_gift_receiver) (gifts)
--   reservation_order(id_business, id) → product_finish_movement(id_business, id_reservation_order)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                            (bigint) row number
--   id_business                   (bigint) the business
--   -id_reservation
--     (No order_type here: it is on the bill, see ORDER TYPE RULE at reservation_order_pending.
--      An item to go on an on-site bill carries the note "to go".)
--     Type: bigint.
--   id_product                    (bigint) the product; never changes
--   -quantity (NUMERIC(14,3), > 0, in Product.unit. Decimal because a line can be
--              sold by weight or volume, e.g. 0.5 kg, and a fraction is also allowed for
--              piece, portion and tray (owner, 2026-11-24, product.unit). It must match
--              the decimal movement quantities it takes from stock.)
--   -price_buy  (numeric(22,6) (UNIT COST RULE, 0349), NOT NULL, BASE currency, per unit. What one unit cost us. Set ONLY by fn_place_order_line
--               (LINE PRICE RULE): the batch's cost_base, or product_prep.cost for a prepared product.
--               correct_batch changes it to the corrected batch's new cost_base (BATCH CORRECTION RULE);
--               nothing else ever changes it.
--               return_items copies each batch's own price_buy unchanged onto the kept part of a
--               returned line, one row per batch.)
--   -price_sell (numeric(19,3), NOT NULL, BASE currency, per unit. What the customer pays for one unit. Set ONLY by
--               fn_place_order_line from product_price.price at that moment (LINE PRICE RULE); the app
--               never sends it. A product with no price is refused (PRICE_MISSING), never saved
--               with an empty price. return_items copies it unchanged onto the kept part of a
--               returned line, so the customer keeps the price they paid.)
--   note                          (text) e.g. "no onion", "to go"; at most 500 characters (INPUT SIZE RULE, 0099, 0100)
--   -customer_number (give number to customer, to know which one what they order without asking about their name, this will help to split the bill)
--     Type: integer.
--   -id_staff (nullable. the staff member who added this order; for a line from the app, the
--              staff member who approved it (fn_place_order_line).)
--     Type: bigint.
--   -id_customer (uuid, nullable. Customer.id of the registered customer who ordered from the app. NO FOREIGN KEY, see CUSTOMER ID RULE.)
--     Nullable: lines added by staff have no customer; only lines approved from the app have one (together with id_staff, the approver).
--     No foreign key on purpose: Customer exists only on the cloud, so a foreign key would make every local insert that fills it fail (CUSTOMER ID RULE).
--   -id_product_prep (nullable. FOREIGN KEY (id_business, id_product_prep) → product_prep(id_business, id). filled when the product is prepared, is_prepared=true)
--     Type: bigint.
--   -id_product_finish (nullable. FOREIGN KEY (id_business, id_product_finish) → product_finish(id_business, id). filled when the product is finished, is_prepared=false)
--     Type: bigint.
--   -parent_order_id (nullable. references reservation_order(id_business, id)
--                     ON DELETE RESTRICT. when FEFO/FIFO splits one order line
--                     across multiple batches, the first row is the parent, rest
--                     point at it. Order lines are never hard-deleted, only
--                     cancelled (is_deleted = true, SOFT-DELETE RULE), and
--                     trg_reservation_order_block_delete refuses a DELETE.)
--     Why RESTRICT: a CASCADE would quietly delete the split children if a parent were ever
--     deleted, and with them the link to their stock movements. (Replaced: ON DELETE CASCADE,
--     "kept in case a future migration needs to clean up an entire reservation".)
--     Type: bigint.
--   -is_printed (boolean, NOT NULL, default false. true only after the printer accepted the ticket;
--               set by the local server's print worker, which prints first and marks second
--               (CLAUDE.md section 2, Printing), one ticket per bill and printer (PRINT TICKET RULE).
--               Split children are true from the start
--               (SPLIT-PRINTING RULE), and so is the kept part of a returned line (return_items):
--               it is already in the customer's hands.)
--   -is_cancel_printed (boolean, NOT NULL, default true, 0337: CANCEL TICKET RULE). false only while a "cancelled" ticket
--               waits to print: set false by trg_reservation_order_cancel_ticket when a line whose ticket already printed
--               is cancelled on an open bill and its section's printers print cancellations (printer.print_cancelled);
--               set true again by mark_lines_printed once the printers took it. Default true, so every older line and every
--               line cancelled before it printed waits for nothing. Why: the kitchen cooks what its ticket says; a dish
--               cancelled after the ticket printed was cooked and wasted. Example: table 5 cancels the grill a minute after
--               Send; the kitchen printer prints "Cancelled: 1 × Grill" and the cook stops.
--   -id_menu (FOREIGN KEY → Menu(id_business, id). The section that prints this line (kitchen,
--             shisha, bar, ...): Menu is the table of sections, and menu_printer maps each Menu
--             row to its printer. Copied from the product's Product.id_menu when the line is
--             added, so the line keeps the section it was printed in even if the product is
--             later moved to another section.)
--     Why id_menu and not id_section: there is no "section" table; the naming rule says a
--     field that points to another table is id_ + that table's name. (Renamed from id_section.)
--     Type: bigint.
--   -is_done (boolean cache. written ONLY by staff tapping "done" or by close_bill function. app never writes)
--   -is_deleted  (boolean, NOT NULL, default false. Soft-delete flag.
--                 false → active line, counts toward Reservation totals.
--                 true  → cancelled line, ignored by totals, still on the row
--                         for history, still linked to its reversal movement.
--                 Written ONLY by trg_reservation_order_soft_delete (which fires
--                 on false→true) and trg_reservation_order_block_delete (which
--                 prevents physical DELETE). App never writes it directly; it
--                 calls cancel_order_line.)
--   -deleted_at  (timestamp, nullable. Stamped automatically by
--                 trg_reservation_order_soft_delete when is_deleted flips to true.)
--   -is_wasted   (boolean, NOT NULL, default false. Set only by cancel_order_line, together
--                 with is_deleted, when staff choose "Wasted": the item was opened, cooked or
--                 served, so its stock is not returned (WASTED LINE RULE). It records the choice
--                 made at cancel time. A later cancel_movement of that damage puts the units back
--                 and leaves this flag set, so the line still shows the mistaken choice.)
--   -deleted_by_staff (nullable. FOREIGN KEY (id_business, deleted_by_staff) → Staff(id_business, id). who cancelled the line. NULL if the
--                      system cancelled it.)
--     Type: bigint.
--   -id_reservation_order_pending (nullable. The reservation_order_pending.id this line was
--                      approved from. Set only on lines that came from an online order, and
--                      only on the parent row when the line is split across batches (split
--                      children have parent_order_id instead). NULL for lines staff add, and
--                      for the kept part of a returned line (return_items: the cancelled
--                      original keeps the link).
--                      NO FOREIGN KEY: reservation_order_pending exists only on the cloud
--                      (CLOUD ONLY), same reason as CUSTOMER ID RULE.)
--     Why: approving an online order writes on two servers (the line on the local
--     server, the 'approved' status on the cloud), which cannot be one transaction.
--     If the internet drops between the two, the order still shows 'pending', the
--     waiter approves it again, and without this field the customer gets the dish
--     twice on the bill and stock goes down twice. With it, fn_place_order_line sees the
--     line already exists and adds nothing, so approving twice is harmless.
--     Type: bigint.
--   -id_reservation_gift_receiver (nullable. FOREIGN KEY → Reservation(id_business, id). Set only on
--                      a line that is a gift (GIFT WISH RULE): the WISHER's bill. The line itself
--                      is on the gifter's bill (id_reservation), which pays for it.)
--     Why: the item is billed to one table but served to another. The local server cannot
--     read the pending row (cloud only), so the line must carry the receiver itself; the
--     kitchen ticket reads it to print where to deliver.
--     Type: bigint.
--   created_at, updated_at        (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_reservation_order_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_reservation_order_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_reservation_order_soft_delete     BEFORE UPDATE (cancel) → triggers/fn_reservation_order_soft_delete.sql
--   trg_reservation_order_cancel_ticket   BEFORE UPDATE (cancel) → triggers/fn_reservation_order_cancel_ticket.sql: a
--                                         printed line cancelled on an open bill waits for its "cancelled" ticket (0337)
--                                         (a closed bill's line only through return_items, CLOSED BILL RULE)
--   trg_reservation_order_block_undelete  BEFORE UPDATE → triggers/fn_reservation_order_block_undelete.sql
--   trg_reservation_order_lock_fields     BEFORE UPDATE → triggers/fn_reservation_order_lock_fields.sql
--   trg_reservation_order_block_delete    BEFORE DELETE → triggers/fn_reservation_order_block_delete.sql
--   trg_reservation_order_apply_insert / _cancel / _cost  AFTER … → triggers/fn_reservation_apply_line.sql
--   trg_reservation_order_guard  BEFORE INSERT OR UPDATE OF is_done → triggers/fn_reservation_order_guard.sql: no new line on a
--                               closed bill (except the kept part of a returned line), a ready line stays ready there, a new
--                               line needs an active product (DATABASE IS THE GATE RULE, 0068)
--   trg_reservation_order_quantity_whole  BEFORE INSERT OR UPDATE OF quantity → triggers/fn_quantity_whole_piece.sql: a piece
--                               product's quantity is a whole number (QUANTITY_WHOLE, UNIT RULE, 0366)
-- FUNCTIONS:     rpc/send_order.sql (and fn_place_order_line), rpc/cancel_order_line.sql,
--                rpc/approve_online_order.sql, rpc/return_items.sql, rpc/correct_batch.sql,
--                rpc/mark_lines_printed.sql, rpc/set_line_done.sql, rpc/close_bill.sql, rpc/read_costs.sql (reads price_buy),
--                rpc/list_app_order_lines.sql (the shop PC: which app orders are on its bills, 0158),
--                rpc/fn_print_jobs.sql (what to print next, 0177), rpc/list_print_problems.sql (reads)
-- RULES:
--   Columns: logins do not read price_buy from the table (COST READ RULE, 0104); the owner and view_reports read it
--     through read_costs('line', ids). A column added later is added to the table's SELECT list for logins in the
--     same migration.
--   CHECK (char_length(note) <= 500) NOT VALID (reservation_order_note_check, INPUT SIZE RULE, 0100): send_order says
--     it first (0099). Why: the note prints on the kitchen ticket. Example: a waiter pastes a page of text into "no onion";
--     the kitchen printer prints metres of paper and the kitchen screen slows down.
--   CHECK quantity a real number (not NaN or ±Infinity). Why: NaN orders above every number, so it passes
--     every "> 0" check. Example: damage of NaN cans made the stock NaN, and then 50,000 cans sold from 10 (0039).
--   CHECK quantity > 0; prices >= 0.
--   CHECK (is_cancel_printed OR is_deleted) NOT VALID (reservation_order_cancel_ticket_check, 0337): only a cancelled line
--     waits for a "cancelled" ticket. Why: a line still on the bill printing "Cancelled" would send the cook the wrong way.
--   CHECK wasted only when cancelled; deleted_at set exactly when is_deleted.
--   Bill, product, quantity, prices and batch never change after saving (LINE_LOCKED).
--   #activate realtime table
--
--   INDEX (id_business, deleted_at) WHERE deleted_at IS NOT NULL (0272)
--     Why: the Reports page counts items brought back to a closed bill on the day they came back (REFUND DAY RULE);
--     without it, a "Today" report read every line the business ever had.
--   UNIQUE INDEX (id_business, id_reservation_order_pending) WHERE NOT is_deleted
--     Why: guarantees one bill line per online order line even if two waiters approve the
--     same order at the same moment. Cancelled lines do not count here (0218): lines made before 2026-12-07 may hold a cancelled
--     line and a live one for the same dish. Since 0265 the functions add nothing for a dish that has any line, a cancelled one
--     too (ONE LINE PER APP DISH). Because approve_online_order places all lines of an
--     order in one transaction, it also guarantees one bill per order (see that function). NULLs do not conflict, so staff-added lines and
--     split children are not affected.
--
--   CHECK (
--     (id_product_prep IS NOT NULL AND id_product_finish IS NULL)
--     OR
--     (id_product_prep IS NULL AND id_product_finish IS NOT NULL)
--   )   -- exactly one: prepared product OR finished product, never both, never neither
--
--   CHECK (is_wasted = false OR is_deleted = true)
--     only a cancelled line can be wasted (WASTED LINE RULE).
--
--   Triggers:
--
--     trg_reservation_order_soft_delete (BEFORE UPDATE ON reservation_order)
--       Fires only when is_deleted flips false → true. (Other updates — is_done,
--       is_printed, note — do nothing here.)
--
--       WHEN (OLD.is_deleted = false AND NEW.is_deleted = true)
--
--       Step 1: lock the bill first, then the product (LOCK BEFORE READ order: bill → product → batch; the
--       reversal movements below lock the batches).
--       PERFORM 1 FROM Reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
--       No closed-bill check here: cancelling a line lowers the bill's total, so on a closed
--       bill the action fails at the end of the transaction (BILL_CLOSED) unless return_items
--       gives the money back in the same call (CLOSED BILL BALANCE RULE).
--       (Replaced: this step refused every cancel on a closed bill.)
--
--       Step 2: split-child direct-cancel guard.
--       The SPLIT-PRINTING RULE requires cancelling the parent, not a child.
--       Depth 1 = user DML fired this trigger. Depth > 1 = we are inside the
--       parent's cascade (which is allowed). Reject only depth = 1.
--       IF NEW.parent_order_id IS NOT NULL AND pg_trigger_depth() = 1 THEN
--         RAISE EXCEPTION
--           'cannot cancel split child %.% independently; cancel the parent row (id=%) instead',
--           NEW.id_business, NEW.id, NEW.parent_order_id
--           USING ERRCODE = 'check_violation';
--       END IF;
--
--       Step 3: if this is a parent (parent_order_id IS NULL), cascade the
--       cancellation to its split children FIRST. The UPDATE below re-fires
--       this trigger for each child at depth 2 — the child reverses its own
--       sold movement, stamps deleted_at, and skips Step 3 because its
--       parent_order_id is NOT NULL.
--       IF NEW.parent_order_id IS NULL THEN
--         UPDATE reservation_order
--            SET is_deleted       = true,
--                is_wasted        = NEW.is_wasted,
--                deleted_by_staff = NEW.deleted_by_staff
--          WHERE id_business      = NEW.id_business
--            AND parent_order_id  = NEW.id
--            AND is_deleted       = false;
--         Children with is_deleted already true are skipped — their movements
--         were already reversed by a previous cancel.
--       END IF;
--
--       Step 4: reverse this row's own sold movements.
--       (Applies to both the parent and each cascaded child.)
--       For each unreversed sold movement that points at this order line:
--         FOR each m IN
--           SELECT pm.id, pm.id_product_finish, pm.quantity
--           FROM product_finish_movement pm
--           WHERE pm.id_business = NEW.id_business
--             AND pm.id_reservation_order = NEW.id
--             AND pm.type = 'sold'
--             AND pm.quantity > 0
--             AND NOT EXISTS (SELECT 1 FROM product_finish_movement r
--                             WHERE r.id_business = pm.id_business
--                               AND r.id_reversed_movement = pm.id)
--         LOOP
--           INSERT INTO product_finish_movement
--             (id_business, id_product_finish, type, quantity, id_staff,
--              id_reversed_movement, id_reservation_order, note)
--           VALUES
--             (NEW.id_business, m.id_product_finish, 'sold', -m.quantity, NULL,
--              m.id, NEW.id, 'auto-reversal: order line cancelled');
--           IF NEW.is_wasted THEN
--             WASTED LINE RULE: the item was used, so it stays out of stock as damage.
--             Linked to the line (id_reservation_order), so only the line decides about it:
--             cancel_movement refuses to reverse it on its own.
--             INSERT INTO product_finish_movement
--               (id_business, id_product_finish, type, quantity, id_staff, id_reservation_order, note)
--             VALUES
--               (NEW.id_business, m.id_product_finish, 'damaged', m.quantity,
--                NEW.deleted_by_staff, NEW.id, 'wasted: order line cancelled');
--           END IF;
--         END LOOP;
--
--       Each reversal INSERT fires fn_product_finish_apply_movement which
--       restores product_finish.item_left, cascading to
--       fn_product_apply_item_left to restore product.item_left. For a
--       wasted line the damaged movement then takes the same quantity out again,
--       so the batch ends where it was; it can never go below zero.
--
--       NEW.deleted_at := now();
--       RETURN NEW;
--
--     trg_reservation_order_block_undelete (BEFORE UPDATE ON reservation_order)
--       Fires on any change to a line that is already cancelled:
--       WHEN (OLD.is_deleted = true AND (NEW.is_deleted = false
--             OR NEW.is_wasted IS DISTINCT FROM OLD.is_wasted
--             OR NEW.deleted_by_staff IS DISTINCT FROM OLD.deleted_by_staff
--             OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at))
--       RAISE EXCEPTION
--         'order line %.% is already cancelled and cannot change; add a new order line instead',
--         NEW.id_business, NEW.id
--         USING ERRCODE = 'check_violation',
--               DETAIL  = json_build_object('code','LINE_ALREADY_CANCELLED','table','reservation_order','id',NEW.id)::text;
--       Why also is_wasted: the stock moves only when a line goes from active to cancelled, so
--       changing "put back" into "wasted" afterwards would move no stock, and the item and the
--       stock would tell different stories. Backstop for cancel_order_line's own check
--       (REQUEST VALIDATION RULE). (Replaced: it blocked only un-cancelling.)
--
--     trg_reservation_order_lock_fields (BEFORE UPDATE ON reservation_order)
--       Fires: WHEN (OLD.id_reservation    IS DISTINCT FROM NEW.id_reservation
--                    OR OLD.id_product        IS DISTINCT FROM NEW.id_product
--                    OR OLD.quantity          IS DISTINCT FROM NEW.quantity
--                    OR OLD.price_sell        IS DISTINCT FROM NEW.price_sell
--                    OR OLD.price_buy         IS DISTINCT FROM NEW.price_buy
--                    OR OLD.id_product_finish IS DISTINCT FROM NEW.id_product_finish
--                    OR OLD.id_product_prep   IS DISTINCT FROM NEW.id_product_prep
--                    OR OLD.parent_order_id   IS DISTINCT FROM NEW.parent_order_id)
--       Exception: price_buy alone may change while correct_batch runs
--       (current_setting('app.correct_batch', true) = 'on'), to the corrected batch's
--       cost_base; fn_reservation_apply_line then fixes the bill's profit (BATCH CORRECTION
--       RULE). price_sell never changes, so what the customer owes never changes.
--       RAISE EXCEPTION
--         'order line %.%: bill, product, quantity, prices and batch cannot change after it is saved',
--         NEW.id_business, NEW.id
--         USING ERRCODE = 'check_violation',
--               DETAIL  = json_build_object('code','LINE_LOCKED','table','reservation_order','id',NEW.id)::text,
--               HINT    = 'Cancel the line (cancel_order_line) or return part of it (return_items).';
--       A missing safeguard, not a current bug: no function edits these fields (only
--       correct_batch, price_buy, see above). Why the
--       database refuses anyway: the stock movements and the bill totals are made when a line
--       is added or cancelled, never when it is edited, so an edit would leave them wrong.
--       Example: a line edited from 2 burgers to 3 charges 3 while stock gave out 2; a line
--       moved from table 5's bill to table 7's raises table 7's total but never lowers table
--       5's. Fewer units, another dish or another table = cancel or return, then a new line.
--       is_done, is_printed, note and the cancel fields stay changeable (the cancel fields only
--       through cancel_order_line, trg_reservation_order_block_undelete).
--
--     trg_reservation_order_block_delete (BEFORE DELETE ON reservation_order)
--       ALWAYS raises:
--       RAISE EXCEPTION
--         'reservation_order %.% cannot be hard-deleted; set is_deleted = true via cancel_order_line',
--         OLD.id_business, OLD.id
--         USING ERRCODE = 'check_violation';
--
--   Note:  id_place is not on this table on purpose.

CREATE TABLE public.reservation_order (
  id                           bigserial     NOT NULL,
  id_business                  bigint        NOT NULL,
  id_reservation               bigint        NOT NULL,
  id_product                   bigint        NOT NULL,
  quantity                     numeric(14,3) NOT NULL,
  price_buy                    numeric(22,6)        NOT NULL,
  price_sell                   numeric(19,3)        NOT NULL,
  note                         text          NULL,
  customer_number              integer       NULL,
  id_staff                     bigint        NULL,
  id_customer                  uuid          NULL,
  id_product_prep              bigint        NULL,
  id_product_finish            bigint        NULL,
  parent_order_id              bigint        NULL,
  is_printed                   boolean       NOT NULL DEFAULT false,
  is_cancel_printed            boolean       NOT NULL DEFAULT true,
  id_menu                      bigint        NOT NULL,
  is_done                      boolean       NOT NULL DEFAULT false,
  is_deleted                   boolean       NOT NULL DEFAULT false,
  deleted_at                   timestamptz   NULL,
  is_wasted                    boolean       NOT NULL DEFAULT false,
  deleted_by_staff             bigint        NULL,
  id_reservation_order_pending bigint        NULL,
  id_reservation_gift_receiver bigint        NULL,
  created_at                   timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  updated_at                   timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_order_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_order_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_prep_fkey FOREIGN KEY (id_business, id_product_prep)
    REFERENCES public.product_prep (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_batch_fkey FOREIGN KEY (id_business, id_product_finish)
    REFERENCES public.product_finish (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_parent_fkey FOREIGN KEY (id_business, parent_order_id)
    REFERENCES public.reservation_order (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_deleted_by_fkey FOREIGN KEY (id_business, deleted_by_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_gift_fkey FOREIGN KEY (id_business, id_reservation_gift_receiver)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_one_source_check
    CHECK ((id_product_prep IS NULL) <> (id_product_finish IS NULL)),
  CONSTRAINT reservation_order_quantity_check CHECK (quantity > 0),
  CONSTRAINT reservation_order_price_check CHECK (price_buy >= 0 AND price_sell >= 0),
  CONSTRAINT reservation_order_wasted_check CHECK (NOT is_wasted OR is_deleted),
  CONSTRAINT reservation_order_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  -- *_finite: a real number. NaN orders above every number, so it passes every "> 0" check (REQUEST VALIDATION RULE)
  CONSTRAINT reservation_order_quantity_finite CHECK (quantity <> 'NaN'::numeric AND quantity <> 'Infinity'::numeric AND quantity <> '-Infinity'::numeric),
  -- INPUT SIZE RULE (0100, NOT VALID: SAFE CONSTRAINT RULE): staff type it; it prints on the kitchen ticket
  CONSTRAINT reservation_order_note_check CHECK (pg_catalog.char_length(note) <= 500),
  -- CANCEL TICKET RULE (0337, NOT VALID: SAFE CONSTRAINT RULE): only a cancelled line waits for a "cancelled" ticket
  CONSTRAINT reservation_order_cancel_ticket_check CHECK (is_cancel_printed OR is_deleted)
);

CREATE INDEX reservation_order_bill_idx ON public.reservation_order (id_business, id_reservation);
CREATE INDEX reservation_order_parent_idx ON public.reservation_order (id_business, parent_order_id);
-- 0218: one line per app order among the lines not cancelled (it was a UNIQUE constraint over all of them)
CREATE UNIQUE INDEX reservation_order_pending_key ON public.reservation_order (id_business, id_reservation_order_pending)
  WHERE NOT is_deleted;
CREATE INDEX reservation_order_unprinted_idx ON public.reservation_order (id_business, created_at)
  WHERE NOT is_printed;
-- 0272: the lines taken off, by when: report_period_sales finds a closed bill whose items came back in the period
-- (REFUND DAY RULE) without reading every line of the business
CREATE INDEX reservation_order_deleted_idx ON public.reservation_order (id_business, deleted_at)
  WHERE deleted_at IS NOT NULL;
