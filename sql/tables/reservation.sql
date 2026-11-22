-- reservation:
-- -id
-- -id_business
-- -order_type
-- -id_place
-- -id_booking
-- -total
-- -final_total
-- -profit
-- -final_profit
-- -paid
-- -is_paid
-- -is_discharged
-- -discharged_at
-- -join_token
-- -created_at
-- -updated_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A bill: a table's dinner, a hotel stay, a shop checkout, a delivery order, a
--                booking's deposit. Its lines, discount and money rows belong to it. All money
--                fields are caches kept by triggers, in the base currency.
-- USED BY:       floor / checkout / rooms pages (open_bill, open_booking_bill: 'take_orders';
--                close_bill: 'take_payment'), approve_online_order, the corrections, get_my_bill
--                (customers), join_reservation (cloud), the print worker.
-- RELATIONSHIPS:
--   place(id_business, id) → reservation(id_business, id_place)   (one open bill per place)
--   booking(id_business, id) → reservation(id_business, id_booking)   (one-to-one)
--   reservation(id_business, id) → reservation_order, reservation_transaction (one-to-many),
--     reservation_discount, customer_order_tracking (one-to-one), join_table and
--     reservation_order_pending on the cloud (one-to-many)
-- FIELDS:
--   id             (bigint) the bill number
--   id_business    (bigint) the business
--   order_type     (order_type: on_site | takeaway | delivery) how the customer receives it
--   id_place       (bigint) the table / room / counter; NULL for takeaway, delivery, a retail
--                  checkout, or a deposit bill until the guest arrives
--   id_booking     (bigint) set only on a booking's deposit bill (open_booking_bill); never changes
--   total          (bigint) sum of ROUND(quantity × price_sell) of the active lines
--   final_total    (bigint) total after the discount
--   profit         (bigint) total minus the lines' cost
--   final_profit   (bigint) final_total minus the lines' cost
--   paid           (bigint) its 'payment', 'refund', 'write_off' and 'debt' rows, base currency
--   is_paid        (boolean) final_total − paid <= 0; written only by fn_reservation_set_is_paid
--   is_discharged  (boolean) true = closed; set only by close_bill
--   discharged_at  (timestamptz) when it closed
--   join_token     (uuid) random code in the join QR, so nobody can guess another bill's QR
--   created_at, updated_at (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_reservation_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_reservation_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_reservation_set_is_paid        BEFORE INSERT OR UPDATE → triggers/fn_reservation_set_is_paid.sql
--   trg_reservation_check_balance      AFTER INSERT OR UPDATE, DEFERRED → triggers/fn_reservation_check_balance.sql
--   trg_reservation_block_delete       BEFORE DELETE → triggers/fn_reservation_block_delete.sql
--   trg_reservation_block_orphan_children BEFORE DELETE → triggers/fn_reservation_block_orphan_children.sql
--   trg_reservation_discharge_joins    AFTER INSERT OR UPDATE, cloud only, ENABLE ALWAYS
--                                      → triggers/fn_reservation_discharge_joins.sql
-- FUNCTIONS:     rpc/open_bill.sql, rpc/open_booking_bill.sql, rpc/mark_booking_arrived.sql,
--                rpc/close_bill.sql, rpc/approve_online_order.sql, the corrections, rpc/get_my_bill.sql
-- RULES:
--   UNIQUE (id_business, id_place) WHERE open and a place: one open bill per place.
--   UNIQUE (id_business, id_booking) WHERE id_booking: one deposit bill per booking.
--   Money caches NOT NULL DEFAULT 0. A closed bill always balances (CLOSED BILL BALANCE RULE);
--     paid never ends an action below 0.
--   CHECK discharged_at set exactly when is_discharged.
--   Never hard-deleted (two delete-blocking triggers, and no DELETE privilege).

CREATE TABLE public.reservation (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  order_type    public.order_type NOT NULL,
  id_place      bigint      NULL,
  id_booking    bigint      NULL,
  total         bigint      NOT NULL DEFAULT 0,
  final_total   bigint      NOT NULL DEFAULT 0,
  profit        bigint      NOT NULL DEFAULT 0,
  final_profit  bigint      NOT NULL DEFAULT 0,
  paid          bigint      NOT NULL DEFAULT 0,
  is_paid       boolean     NOT NULL DEFAULT true,
  is_discharged boolean     NOT NULL DEFAULT false,
  discharged_at timestamptz NULL,
  join_token    uuid        NOT NULL DEFAULT gen_random_uuid(),
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_place_fkey FOREIGN KEY (id_business, id_place)
    REFERENCES public.place (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_booking_fkey FOREIGN KEY (id_business, id_booking)
    REFERENCES public.booking (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discharged_check CHECK (is_discharged = (discharged_at IS NOT NULL))
);

CREATE UNIQUE INDEX reservation_open_place_idx ON public.reservation (id_business, id_place)
  WHERE NOT is_discharged AND id_place IS NOT NULL;
CREATE UNIQUE INDEX reservation_booking_idx ON public.reservation (id_business, id_booking)
  WHERE id_booking IS NOT NULL;
CREATE INDEX reservation_created_idx ON public.reservation (id_business, created_at);
