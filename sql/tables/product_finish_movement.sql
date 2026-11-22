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
-- USED BY:       place_order_line ('sold'), record_damage / record_write_off / record_consumption /
--                record_return_to_supplier, cancel_movement, the cancel-line trigger, return_items;
--                stock reports.
-- RELATIONSHIPS:
--   product_finish(id_business, id) → product_finish_movement(id_business, id_product_finish)
--   reservation_order(id_business, id) → product_finish_movement(id_business, id_reservation_order)
--   product_finish_movement(id_business, id) → itself (id_reversed_movement, one-to-one)
-- FIELDS:
--   id                    (bigint) row number
--   id_business           (bigint) the business
--   id_product_finish     (bigint) the batch
--   type                  (movement_type: sold | damaged | returned_to_supplier | write_off | consumed)
--   quantity              (numeric(14,3)) normal rows > 0; reversal rows < 0
--   id_reservation_order  (bigint) the order line, on 'sold' rows and on 'damaged' rows made by a
--                         line (a wasted cancel, return_items); such a row is never reversed alone
--   id_staff              (bigint) who recorded it; NULL for system 'sold' rows
--   id_reversed_movement  (bigint) the row this one reverses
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
--   trg_product_finish_movement_immutable BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     rpc/place_order_line.sql, rpc/record_damage.sql, rpc/record_write_off.sql,
--                rpc/record_consumption.sql, rpc/record_return_to_supplier.sql, rpc/cancel_movement.sql,
--                rpc/return_items.sql
-- RULES:
--   CHECK normal rows positive, reversal rows negative.
--   UNIQUE (id_business, id_reversed_movement): reversed once.
--   Append-only. A batch never goes below zero (fn_product_finish_apply_movement, INSUFFICIENT_STOCK).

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
    (id_reversed_movement IS NULL AND quantity > 0) OR (id_reversed_movement IS NOT NULL AND quantity < 0))
);

CREATE INDEX product_finish_movement_batch_idx ON public.product_finish_movement (id_business, id_product_finish);
CREATE INDEX product_finish_movement_line_idx ON public.product_finish_movement (id_business, id_reservation_order);
CREATE INDEX product_finish_movement_created_idx ON public.product_finish_movement (id_business, created_at);
