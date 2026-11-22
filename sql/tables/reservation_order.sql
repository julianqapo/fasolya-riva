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
--                are set by place_order_line, never by the app (LINE PRICE RULE). A cancelled
--                line stays, marked is_deleted.
-- USED BY:       order screens (place_order_line: 'take_orders'; cancel_order_line:
--                'cancel_order_line'), approve_online_order, return_items, the print worker,
--                kitchen screens (is_done), get_my_bill.
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_order(id_business, id_reservation)
--   product, product_prep, product_finish, menu, staff (id_business, id_x)
--   reservation_order(id_business, id) → reservation_order(id_business, parent_order_id) (split children)
--   reservation(id_business, id) → reservation_order(id_business, id_reservation_gift_receiver) (gifts)
--   reservation_order(id_business, id) → product_finish_movement(id_business, id_reservation_order)
-- FIELDS:
--   id                            (bigint) row number
--   id_business                   (bigint) the business
--   id_reservation                (bigint) the bill; never changes
--   id_product                    (bigint) the product; never changes
--   quantity                      (numeric(14,3)) in Product.unit, > 0; never changes
--   price_buy                     (bigint) base, per unit: the batch's cost_base or the prep cost;
--                                 changed only by correct_batch
--   price_sell                    (bigint) base, per unit: product_price at that moment; never changes
--   note                          (text) e.g. "no onion", "to go"
--   customer_number               (integer) which person at the table, to split the bill
--   id_staff                      (bigint) who added it; for an app line, who approved it
--   id_customer                   (uuid) the app customer who ordered it; NO FOREIGN KEY
--   id_product_prep               (bigint) set for a prepared product
--   id_product_finish             (bigint) set for a finished product (the batch)
--   parent_order_id               (bigint) the parent row of a split line
--   is_printed                    (boolean) true only after the printer accepted the ticket;
--                                 split children start true
--   id_menu                       (bigint) the section that prints it, copied from the product
--   is_done                       (boolean) the kitchen marked it ready, or close_bill
--   is_deleted                    (boolean) cancelled; set only through cancel_order_line
--   deleted_at                    (timestamptz) set by the cancel trigger
--   is_wasted                     (boolean) cancelled as used (stock not returned)
--   deleted_by_staff              (bigint) who cancelled it
--   id_reservation_order_pending  (bigint) the app order line it came from; NO FOREIGN KEY
--                                 (cloud-only row); only on the parent row
--   id_reservation_gift_receiver  (bigint) for a gift: the wisher's bill, where it is served
--   created_at, updated_at        (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_reservation_order_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_reservation_order_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_reservation_order_soft_delete     BEFORE UPDATE (cancel) → triggers/fn_reservation_order_soft_delete.sql
--   trg_reservation_order_block_undelete  BEFORE UPDATE → triggers/fn_reservation_order_block_undelete.sql
--   trg_reservation_order_lock_fields     BEFORE UPDATE → triggers/fn_reservation_order_lock_fields.sql
--   trg_reservation_order_block_delete    BEFORE DELETE → triggers/fn_reservation_order_block_delete.sql
--   trg_reservation_order_apply_insert / _cancel / _cost  AFTER … → triggers/fn_reservation_apply_line.sql
-- FUNCTIONS:     rpc/place_order_line.sql (and fn_place_order_line), rpc/cancel_order_line.sql,
--                rpc/approve_online_order.sql, rpc/return_items.sql, rpc/correct_batch.sql,
--                rpc/mark_lines_printed.sql, rpc/set_line_done.sql, rpc/close_bill.sql
-- RULES:
--   CHECK exactly one of id_product_prep / id_product_finish.
--   CHECK quantity > 0; prices >= 0.
--   CHECK wasted only when cancelled; deleted_at set exactly when is_deleted.
--   UNIQUE (id_business, id_reservation_order_pending): one bill line per app order line, so a
--     repeated approval never adds the dish twice.
--   parent_order_id ON DELETE RESTRICT (decided 2026-11-22): lines are never hard-deleted.
--   Bill, product, quantity, prices and batch never change after saving (LINE_LOCKED).

CREATE TABLE public.reservation_order (
  id                           bigserial     NOT NULL,
  id_business                  bigint        NOT NULL,
  id_reservation               bigint        NOT NULL,
  id_product                   bigint        NOT NULL,
  quantity                     numeric(14,3) NOT NULL,
  price_buy                    bigint        NOT NULL,
  price_sell                   bigint        NOT NULL,
  note                         text          NULL,
  customer_number              integer       NULL,
  id_staff                     bigint        NULL,
  id_customer                  uuid          NULL,
  id_product_prep              bigint        NULL,
  id_product_finish            bigint        NULL,
  parent_order_id              bigint        NULL,
  is_printed                   boolean       NOT NULL DEFAULT false,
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
  CONSTRAINT reservation_order_pending_key UNIQUE (id_business, id_reservation_order_pending),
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
  CONSTRAINT reservation_order_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

CREATE INDEX reservation_order_bill_idx ON public.reservation_order (id_business, id_reservation);
CREATE INDEX reservation_order_parent_idx ON public.reservation_order (id_business, parent_order_id);
CREATE INDEX reservation_order_unprinted_idx ON public.reservation_order (id_business, created_at)
  WHERE NOT is_printed;
