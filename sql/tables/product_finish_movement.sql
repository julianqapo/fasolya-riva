-- product_finish_movement:
-- -id
-- -id_business
-- -id_product_finish
-- -type
-- -quantity
-- -id_reservation_order
-- -id_staff
-- -id_reversed_movement
-- -note
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Every unit that leaves a batch, and why: sold, consumed while cooking, damaged,
--                returned to the supplier, written off. Append-only stock ledger; a mistake is
--                undone by a reversal row.
-- USED BY:       fn_place_order_line ('sold'), record_damage / record_write_off / record_consumption /
--                record_return_to_supplier, cancel_movement, the cancel-line trigger, return_items;
--                stock reports.
-- RELATIONSHIPS:
--   product_finish(id_business, id) → product_finish_movement(id_business, id_product_finish)
--   reservation_order(id_business, id) → product_finish_movement(id_business, id_reservation_order)
--   product_finish_movement(id_business, id) → itself (id_reversed_movement, one-to-one)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                    (bigint) row number
--   id_business           (bigint) the business
--   id_product_finish     (bigint) the batch
--   -type (ENUM: 'sold', 'damaged', 'returned_to_supplier', 'write_off', 'consumed')
--       sold                  = customer bought it (via fn_place_order_line, FEFO/FIFO)
--       consumed              = used up while preparing food (via record_consumption, on
--                               the batch staff choose). Staff estimate it at the end of the day.
--                               Why: when a prepared product (hummus) is made from
--                               finished products (chickpeas, oil), nobody measures how
--                               much each dish used, so stock would never go down for
--                               them. The end-of-day estimate takes it out of stock.
--       damaged               = broken / lost / spilled inside the business, or a cancelled
--                               order line that was already used (WASTED LINE RULE)
--       returned_to_supplier  = given back to supplier; reduces what we owe on the invoice
--       write_off             = expired / thrown away; no supplier credit
--   -quantity (NUMERIC(14,3), never 0, in Product.unit. Whole numbers for 'piece' (0366, UNIT RULE;
--              trg_product_finish_movement_quantity_whole); decimals allowed for 'kg' and 'litre'.
--              Normal rows are positive; reversal rows are negative)
--   -id_reservation_order (nullable. FK → reservation_order(id_business, id).
--                          Set on 'sold' rows (the order line that consumed the
--                          stock; when the line is cancelled,
--                          trg_reservation_order_soft_delete uses it to find the
--                          sold movement and reverse it) and on 'damaged' rows
--                          written because of a line (a wasted cancel, return_items).
--                          A sold movement is never reversed on its own: only
--                          cancelling the line does that. A damaged movement is,
--                          including one that points at a line (cancel_movement):
--                          the line stays cancelled and the units go back.
--                          NULL for every other damaged / returned_to_supplier /
--                          write_off / consumed row.
--     Type: bigint.
--   -id_staff (nullable. who recorded it. NULL for system-generated 'sold' rows)
--     Type: bigint.
--   -id_reversed_movement (nullable. if this row cancels a mistake, points to the
--                          original. A reversal trigger fills type, id_product_finish
--                          and quantity = original.quantity × -1 automatically.)
--     Type: bigint.
--   note                  (text)
--   created_at            (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_finish_movement_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_finish_movement_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_finish_movement_reverse  BEFORE INSERT WHEN reversing → triggers/fn_product_finish_movement_reverse.sql
--   trg_product_finish_movement_apply    AFTER INSERT → triggers/fn_product_finish_apply_movement.sql
--   trg_product_finish_movement_invoice  AFTER INSERT WHEN returned_to_supplier → triggers/fn_invoice_apply_stock.sql (B)
--   trg_product_finish_movement_supplier_removed BEFORE INSERT WHEN returned_to_supplier, skips sync pushes
--                               → triggers/fn_removed_supplier_stock_frozen.sql (SUPPLIER_REMOVED, 0348)
--   trg_product_finish_movement_immutable BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
--   trg_product_finish_movement_quantity_whole  BEFORE INSERT OR UPDATE OF quantity → triggers/fn_quantity_whole_piece.sql: a piece
--                               product's quantity is a whole number (QUANTITY_WHOLE, UNIT RULE, 0366)
-- FUNCTIONS:     rpc/fn_place_order_line.sql, rpc/record_damage.sql, rpc/record_write_off.sql,
--                rpc/record_consumption.sql, rpc/record_return_to_supplier.sql, rpc/cancel_movement.sql,
--                rpc/return_items.sql
-- RULES:
--   CHECK quantity a real number (not NaN or ±Infinity). Why: NaN orders above every number, so it passes
--     every "> 0" check. Example: damage of NaN cans made the stock NaN, and then 50,000 cans sold from 10 (0039).
--   Append-only. A batch never goes below zero (fn_product_finish_apply_movement, INSUFFICIENT_STOCK).
--   PRIMARY KEY (id_business, id)
--
--   CHECK (
--     (id_reversed_movement IS NULL     AND quantity > 0)
--     OR
--     (id_reversed_movement IS NOT NULL AND quantity < 0)
--   )
--     normal movements are positive; reversal rows are negative.
--     summing quantity across all movements (including reversals) gives
--     the net outflow: quantity − SUM = item_left.
--
--   UPDATE and DELETE are blocked by trg_product_finish_movement_immutable → fn_raise_immutable.
--   Corrections are new rows with id_reversed_movement set.
--
--   UNIQUE (id_business, id_reversed_movement)   -- a row can be cancelled only once
--   FOREIGN KEY (id_business, id_reversed_movement) REFERENCES product_finish_movement(id_business, id)
--     per business, same reason as reservation_transaction.
--
--   INDEX (id_business, id_product_finish)
--   INDEX (id_business, id_reservation_order)   -- used by trg_reservation_order_soft_delete
--   INDEX (id_business, created_at)   -- for date-range reports (not partitioned, PARTITIONING RULE)
--
--   Purpose:
--
--     Every unit that leaves a product_finish batch gets a movement row saying
--     WHY it left. Without this table, product_finish.item_left alone cannot
--     distinguish a sale from damage from a supplier return — all three
--     decrement item_left, but only a supplier return reduces Invoice.total.
--
--   Who writes it:
--     fn_place_order_line          → type='sold' (one row per FEFO/FIFO split part)
--     record_damage             → type='damaged' (on the batch staff choose)
--     trg_reservation_order_soft_delete → type='damaged' for a wasted cancelled line
--                                 (WASTED LINE RULE), after reversing its sold movement
--     record_return_to_supplier → type='returned_to_supplier'
--     record_write_off          → type='write_off'
--     record_consumption        → type='consumed' (on the batch staff choose)
--     return_items              → type='sold' for the kept part of a returned line, and
--                                 type='damaged' for returned units that cannot be sold again
--                                 (CLOSED BILL BALANCE RULE)
--     cancel_movement           → reversal row (id_reversed_movement set)
--
--     The app never writes product_finish.item_left directly. item_left is
--     derived: quantity − SUM(movements.quantity) for this batch. A trigger
--     keeps it current on every movement INSERT / UPDATE / DELETE.
--
--   How it flows (a batch corrected by correct_batch follows the same chain: item_left →
--   product.item_left, and fn_invoice_apply_stock Trigger C → final_total → summaries):
--     movement INSERT/UPDATE/DELETE
--       → fn_product_finish_apply_movement   (updates product_finish.item_left)
--         → fn_product_apply_item_left   (cascade: product.item_left)
--       → fn_invoice_apply_stock             (only WHEN type='returned_to_supplier')
--         → fn_invoice_recompute_final_total (WHEN Invoice.total changed)
--           → fn_supplier_summary_recompute  (WHEN Invoice.final_total or amount_paid changed)
--             → fn_business_summary_recompute(WHEN total_due changed)
--
--   Reversal trigger (BEFORE INSERT on product_finish_movement,
--                     if id_reversed_movement is set):
--     look up the original row
--     reject if the original is itself a reversal (id_reversed_movement IS NOT NULL)
--
--     GUARD: a 'sold' movement cannot be reversed directly. The only
--     legitimate reversal of a sold movement is the automatic one fired
--     by trg_reservation_order_soft_delete when an order line is
--     cancelled. A direct reversal would restore stock while leaving the
--     order line active and still billed — the same physical unit could
--     be sold again, and the drawer could be drained by double-selling.
--
--     Detection: pg_trigger_depth() = 1 means this INSERT came from
--     top-level DML (a function such as cancel_movement; logins cannot
--     write tables at all, RPC ONLY RULE).
--     pg_trigger_depth() >= 2 means we are inside another trigger (the
--     soft-delete cascade's INSERT). Only the latter is allowed for
--     'sold' movements.
--     A 'damaged' row linked to a line (a wasted cancel, or units that came
--     back broken) CAN be reversed by cancel_movement. The line already left
--     the bill, so this is the only way to put those units back. The line
--     stays cancelled.
--     IF original.type = 'sold' AND pg_trigger_depth() = 1 THEN
--       RAISE MOVEMENT_LINKED
--     END IF;
--
--     damage, returned_to_supplier, write_off and consumed movements
--     CAN be reversed directly (by cancel_movement), linked to a line or not:
--     reversing them does not leave a unit both in stock and on a bill.
--     overwrite id_business, id_product_finish, type from the original
--     set quantity = original.quantity × -1
--
--     So the app only ever inserts positive quantities on normal movements,
--     and on a reversal only passes id_reversed_movement — the trigger fills
--     the rest. Same pattern as reservation_transaction and invoice_transaction.
--   -
--
--   fn_product_finish_apply_movement
--     Fires: AFTER INSERT OR UPDATE OR DELETE ON product_finish_movement FOR EACH ROW
--     Target batch  = COALESCE(NEW.id_product_finish, OLD.id_product_finish)
--     Target biz    = COALESCE(NEW.id_business,     OLD.id_business)
--
--     LOCK product_finish row FOR UPDATE.
--     v_left := quantity − SUM(m.quantity) for this batch
--               (normal and reversal rows both sum in — reversals are negative,
--                so they push item_left back up)
--
--     GUARD: reject any change that would push item_left below zero.
--     This is the last line of defense for movement rows inserted outside
--     fn_place_order_line (record_damage, record_write_off,
--     record_return_to_supplier, or a direct INSERT by a superuser).
--     fn_place_order_line already rejects with a specific message before
--     this point, but the other paths and any future caller need this.
--     IF v_left < 0 THEN
--       RAISE EXCEPTION
--         'batch %.% would go negative: current item_left = %, attempted '
--         'reduction = % would leave %',
--         target_biz, target_batch,
--         v_left - COALESCE((SELECT SUM(m2.quantity) FROM product_finish_movement m2
--                            WHERE m2.id_business = target_biz
--                              AND m2.id_product_finish = target_batch), 0),
--         the delta from THIS row:
--         -COALESCE(NEW.quantity, -OLD.quantity),
--         v_left
--         USING ERRCODE = 'check_violation',
--               DETAIL  = json_build_object('code','INSUFFICIENT_STOCK',
--                           'table','product_finish','id',target_batch)::text,
--               HINT    = 'Available stock cannot go below zero. '
--                         'Reduce the quantity, or add stock via a new batch.';
--       DETAIL code (ERROR LAYERS RULE): staff see a translated "only N left in this batch"
--       instead of a technical error.
--     END IF;
--
--     UPDATE product_finish SET item_left = v_left
--       WHERE id_business = target_biz AND id = target_batch
--     fires fn_product_apply_item_left below.
--
--     Why LOCK: two concurrent sales from the same batch would each read a
--     stale SUM and one would overwrite the other's item_left.
--
--     Why the CHECK (item_left >= 0) is not the primary guard:
--       The CHECK raises a generic 'check_violation' with no context.
--       Users see "new row for relation product_finish violates check
--       constraint" — they can't tell which product, which batch, or by
--       how much. This explicit RAISE fires first with a full message.
--
--   -
--
--   fn_product_apply_item_left
--     Fires: AFTER INSERT OR DELETE ON product_finish FOR EACH ROW,
--            and AFTER UPDATE ON product_finish FOR EACH ROW
--                WHEN (OLD.item_left IS DISTINCT FROM NEW.item_left)
--     Adds the change of one batch to its product, the same way as the bill
--     (fn_reservation_apply_line):
--       INSERT (new batch)            → d := NEW.item_left           (stock up)
--       DELETE (batch deleted)        → d := − OLD.item_left         (stock down)
--       UPDATE of item_left (a sale, damage, return, or its reversal,
--         through fn_product_finish_apply_movement; or a corrected quantity,
--         through correct_batch)
--                                     → d := NEW.item_left − OLD.item_left
--     A batch's product never changes (trg_product_finish_lock_fields), and editing
--     expiry_date leaves item_left as it is, so it does not fire this.
--
--     One statement: the UPDATE locks the product row itself (LOCK BEFORE READ,
--     compare-and-set form), so two sales of the same product from different batches at
--     the same moment queue behind each other and neither loses the other's change.
--     UPDATE product SET item_left = item_left + d
--       WHERE id_business = COALESCE(NEW.id_business, OLD.id_business)
--         AND id          = COALESCE(NEW.id_product,  OLD.id_product);
--     Why add the change instead of adding up every batch again: a product whose only
--     batch is deleted (a typing mistake) stays at 0 instead of an empty value, and it
--     costs the same with 3 batches or 3,000. Example: chickpeas (product.item_left 0) get
--     a batch of 10 kg (product_finish.item_left 10): 10; the batch was typed on the wrong
--     product and is deleted: 0. (Replaced: it added up every batch of the product on each
--     change, and with no batch left the SUM was empty, not 0.)
--     Only one product row is locked, so only sales of the same product wait for each other.
--
--     Expired batches are counted until staff write them off (EXPIRED STOCK RULE).

CREATE TABLE public.product_finish_movement (
  id                   bigserial     NOT NULL,
  id_business          bigint        NOT NULL,
  id_product_finish    bigint        NOT NULL,
  type                 public.movement_type NOT NULL,
  quantity             numeric(14,3) NOT NULL,
  id_reservation_order bigint        NULL,
  id_staff             bigint        NULL,
  id_reversed_movement bigint        NULL,
  note                 text          NULL,
  created_at           timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT product_finish_movement_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_finish_movement_reversed_key UNIQUE (id_business, id_reversed_movement),
  CONSTRAINT product_finish_movement_batch_fkey FOREIGN KEY (id_business, id_product_finish)
    REFERENCES public.product_finish (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_line_fkey FOREIGN KEY (id_business, id_reservation_order)
    REFERENCES public.reservation_order (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_reversed_fkey FOREIGN KEY (id_business, id_reversed_movement)
    REFERENCES public.product_finish_movement (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_movement_sign_check CHECK (
    (id_reversed_movement IS NULL AND quantity > 0) OR (id_reversed_movement IS NOT NULL AND quantity < 0)),
  -- *_finite: a real number. NaN orders above every number, so it passes every "> 0" check (REQUEST VALIDATION RULE)
  CONSTRAINT product_finish_movement_quantity_finite CHECK (quantity <> 'NaN'::numeric AND quantity <> 'Infinity'::numeric AND quantity <> '-Infinity'::numeric)
);

CREATE INDEX product_finish_movement_batch_idx ON public.product_finish_movement (id_business, id_product_finish);
CREATE INDEX product_finish_movement_line_idx ON public.product_finish_movement (id_business, id_reservation_order);
CREATE INDEX product_finish_movement_created_idx ON public.product_finish_movement (id_business, created_at);
