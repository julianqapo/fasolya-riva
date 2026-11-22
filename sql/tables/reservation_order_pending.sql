-- reservation_order_pending:
-- -id
-- -id_business
-- -id_reservation
-- -order_group
-- -order_type
-- -id_product
-- -quantity
-- -note
-- -id_customer
-- -id_contact
-- -id_customer_location
-- -delivery_phone
-- -delivery_address
-- -status
-- -id_staff_approved
-- -approved_at
-- -rejected_reason
-- -is_gift_wish
-- -id_reservation_gifter
-- -id_customer_gifter
-- -created_at
-- -updated_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Orders from the customer app, and gift wishes, waiting for staff. One row per
--                line; one checkout shares one order_group. Staff approve the whole order at once
--                (approve_online_order), which puts the lines on a bill. It never goes into money
--                tables by itself.
-- USED BY:       checkout_order, cancel_pending_order, the gift wish functions, approve_online_order_cloud,
--                set_pending_order_status (the local server, hybrid), the waiting-orders screen.
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_order_pending(id_business, id_reservation)
--     and (id_business, id_reservation_gifter)
--   product(id_business, id) → reservation_order_pending(id_business, id_product)
--   staff(id_business, id) → reservation_order_pending(id_business, id_staff_approved)
--   reservation_order.id_reservation_order_pending holds this row's id (no foreign key)
-- FIELDS:
--   id                     (bigint) row number
--   id_business            (bigint) the business
--   id_reservation         (bigint) the bill: the caller's joined bill (on-site), or empty until
--                          approval (delivery, takeaway); for a wish, the wisher's bill
--   order_group            (uuid) one per checkout, made by checkout_order
--   order_type             (order_type)
--   id_product             (bigint) the product
--   quantity               (numeric(14,3)) > 0
--   note                   (text)
--   id_customer            (uuid) = auth.uid() of who ordered (for a wish, the wisher)
--   id_contact             (bigint) the saved phone chosen (delivery); NO FOREIGN KEY (decided 2026-11-22)
--   id_customer_location   (bigint) the saved address chosen (delivery); NO FOREIGN KEY
--   delivery_phone         (varchar(30)) text copy made at checkout; '[erased]' after account deletion
--   delivery_address       (text) text copy made at checkout; '[erased]' after account deletion
--   status                 (pending_status: pending | approved | rejected | expired | cancelled)
--   id_staff_approved      (bigint) who approved or rejected
--   approved_at            (timestamptz) when approved or rejected
--   rejected_reason        (text) required when rejected
--   is_gift_wish           (boolean) a wish other customers can gift (restaurants only)
--   id_reservation_gifter  (bigint) the gifter's bill, where the item is billed
--   id_customer_gifter     (uuid) the gifter
--   created_at, updated_at (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/checkout_order.sql, rpc/cancel_pending_order.sql, rpc/create_gift_wish.sql,
--                rpc/list_gift_wishes.sql, rpc/gift_wish.sql, rpc/approve_online_order_cloud.sql,
--                rpc/set_pending_order_status.sql, rpc/fn_discharge_join_tables.sql,
--                rpc/delete_customer_account.sql
-- RULES:
--   The CHECKs and UNIQUE of the design notes: status fields match the status; a wish is one
--     on-site item on an open bill; gifter bill and gifter set together, only on wishes, never
--     yourself or your own table; one open wish per customer per business; a delivery has a phone
--     and an address.
--   Never hard-deleted: it is the history of the order.

CREATE TABLE public.reservation_order_pending (
  id                    bigserial     NOT NULL,
  id_business           bigint        NOT NULL,
  id_reservation        bigint        NULL,
  order_group           uuid          NOT NULL,
  order_type            public.order_type NOT NULL,
  id_product            bigint        NOT NULL,
  quantity              numeric(14,3) NOT NULL,
  note                  text          NULL,
  id_customer           uuid          NOT NULL,
  id_contact            bigint        NULL,
  id_customer_location  bigint        NULL,
  delivery_phone        varchar(30)   NULL,
  delivery_address      text          NULL,
  status                public.pending_status NOT NULL DEFAULT 'pending',
  id_staff_approved     bigint        NULL,
  approved_at           timestamptz   NULL,
  rejected_reason       text          NULL,
  is_gift_wish          boolean       NOT NULL DEFAULT false,
  id_reservation_gifter bigint        NULL,
  id_customer_gifter    uuid          NULL,
  created_at            timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  updated_at            timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_order_pending_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_order_pending_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_gifter_bill_fkey FOREIGN KEY (id_business, id_reservation_gifter)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_staff_fkey FOREIGN KEY (id_business, id_staff_approved)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_order_pending_quantity_check CHECK (quantity > 0),
  CONSTRAINT reservation_order_pending_status_check CHECK (
    status = 'pending'
    OR (status = 'approved' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL)
    OR (status = 'rejected' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL AND rejected_reason IS NOT NULL)
    OR (status = 'expired' AND id_customer_gifter IS NULL)
    OR (status = 'cancelled' AND id_customer_gifter IS NULL)),
  CONSTRAINT reservation_order_pending_wish_check CHECK (
    NOT is_gift_wish OR (order_type = 'on_site' AND id_reservation IS NOT NULL AND quantity = 1)),
  CONSTRAINT reservation_order_pending_gifter_pair_check CHECK ((id_reservation_gifter IS NULL) = (id_customer_gifter IS NULL)),
  CONSTRAINT reservation_order_pending_gifter_wish_check CHECK (is_gift_wish OR id_customer_gifter IS NULL),
  CONSTRAINT reservation_order_pending_not_self_check CHECK (id_customer_gifter IS NULL OR id_customer_gifter <> id_customer),
  CONSTRAINT reservation_order_pending_not_own_bill_check CHECK (id_reservation_gifter IS NULL OR id_reservation_gifter <> id_reservation),
  CONSTRAINT reservation_order_pending_delivery_check CHECK (
    order_type <> 'delivery'
    OR (id_contact IS NOT NULL AND id_customer_location IS NOT NULL
        AND delivery_phone IS NOT NULL AND delivery_address IS NOT NULL))
);

CREATE UNIQUE INDEX reservation_order_pending_one_wish_idx ON public.reservation_order_pending (id_business, id_customer)
  WHERE is_gift_wish AND status = 'pending';
CREATE INDEX reservation_order_pending_group_idx ON public.reservation_order_pending (id_business, order_group);
CREATE INDEX reservation_order_pending_waiting_idx ON public.reservation_order_pending (id_business, created_at)
  WHERE status = 'pending';
CREATE INDEX reservation_order_pending_customer_idx ON public.reservation_order_pending (id_customer);
