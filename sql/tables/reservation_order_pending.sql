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
--   The CHECKs and UNIQUE of the DESIGN NOTES below: status fields match the status; a wish is one
--     on-site item on an open bill; gifter bill and gifter set together, only on wishes, never
--     yourself or your own table; one open wish per customer per business; a delivery has a phone
--     and an address.
--   Never hard-deleted: it is the history of the order.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| This table will be used to hold pending orders from customers because their orders goes to the cloud database, the restaurant operates offline first, and the source of truth is the local database on the premise, that is why these orders can not go directly to (reservation_order) because that table has trigger functions, and it effects the money movement and product quantity, and in case the restaurant lost internet connection, but the customer still have internet and can place order, their order does not ruin the database because someone from the inside has to approve it. Image if a customer made an order and the resuratn did not have internet connection, and the restaurant checked out that table, and the next day when he had internet connection, he would notice change in his calculation, so this will act as a safe guard, ensure online users can still order, but they need approval from inside to ensure that record reached the source of truth database.
--|
--|
--| reservation_order_pending:   (DEFINED IN sql/tables/reservation_order_pending.sql)
--| -id
--| -id_business
--| -id_reservation (nullable. The bill this line belongs to. Set for an on-site customer who
--|                  joined a table: checkout_order takes it from the caller's own open join at
--|                  this business, never from the app (CHECKOUT RULE). EMPTY for a new delivery
--|                  or takeaway order: the bill is created when staff approve it.)
--|   -- Why nullable: a new online order has no bill yet, and the customer cannot create
--|   -- one, because the cloud copy of a hybrid business is read-only (SYNC LOCK GUARD).
--| -order_group (uuid, NOT NULL. Created by checkout_order (gen_random_uuid()) once per checkout
--|               and stored on every line of that checkout; the app gets it back to show and
--|               cancel the order, never sends it (CHECKOUT RULE).)
--|   -- Why: one checkout (burger, fries, drink) arrives as several pending rows, one per
--|   -- product. Approving them must put all of them on ONE bill, not one bill each. The
--|   -- approval uses order_group to find the lines of the same checkout (see
--|   -- place_order_line, "bill for a new online order").
--| -order_type (ENUM: 'on_site', 'takeaway', 'delivery'. The type of the bill this order goes on:
--|              for a new delivery / takeaway order, approval creates the bill with this type
--|              (Reservation.order_type); for an on-site customer who joined a table it is 'on_site'.)
--|   -- ORDER TYPE RULE (closed decision): order_type lives on the bill (Reservation) and, before
--|   -- a bill exists, on this pending row. Bill lines (reservation_order) have none.
--|   -- Why: one bill reaches the customer one way (at the table, picked up, or delivered), and
--|   -- order tracking depends on it. A type per line could say 'delivery' on an on-site bill with
--|   -- no address and no tracking, and nobody could tell which is true.
--|   -- One item to go on an on-site bill (a family takes a cake home) is a note on that line,
--|   -- "to go", usually a saved shortcut_order note; it prints on the kitchen ticket.
--| -id_product
--| -quantity (NUMERIC(14,3), > 0, in Product.unit)
--| -note
--| -id_customer (uuid, nullable. the registered customer who ordered from the app. Set by checkout_order to auth.uid(), never sent by the app, see CUSTOMER FROM LOGIN RULE)
--| -id_contact            (nullable. customer_contact.id, the phone to call. Required when
--|                         order_type = 'delivery'. Chosen by the customer at checkout;
--|                         checkout_order refuses one that is not the caller's own.)
--| -id_customer_location  (nullable. customer_location.id, the delivery address. Required when
--|                         order_type = 'delivery'. Chosen by the customer at checkout;
--|                         checkout_order refuses one that is not the caller's own.)
--|   -- NO FOREIGN KEY on id_contact and id_customer_location (closed decision, 2026-11-22): the
--|   -- order keeps its own text copy (delivery_phone, delivery_address), so the customer may
--|   -- remove a saved phone or address while the order waits. A foreign key would refuse that.
--|   -- Why on the pending row: approval creates customer_order_tracking, which needs the
--|   -- phone and address for a delivery. Only the customer knows them, and the pending
--|   -- row is the only thing the customer writes.
--| -delivery_phone    (varchar, nullable. The phone as text, copied from customer_contact by
--|                     checkout_order when the order is placed. Required when
--|                     order_type = 'delivery'. The customer app never sends the text itself.)
--| -delivery_address  (text, nullable. The address as one text (province, city, street, unit
--|                     number), copied from customer_location by checkout_order
--|                     when the order is placed. Required when order_type = 'delivery'.)
--|   -- Why copied at checkout and not looked up at approval: (1) approval then needs ONE
--|   -- read (the pending rows) instead of three; (2) if the customer edits or deletes that
--|   -- saved address while the order waits, the order still has the address it was placed
--|   -- with, so approval never fails and the driver goes where the customer asked.
--| -status (ENUM: 'pending', 'approved', 'rejected', 'expired', 'cancelled')
--|   -- 'expired' = its bill closed before it was approved: a normal app order still waiting on a
--|   -- table's bill, or a gift wish nobody gifted (BILL CLOSED, ORDERS WAITING)
--|   -- (GIFT WISH RULE).
--|   -- 'cancelled' = the CUSTOMER cancelled while it was still waiting (cancel_pending_order).
--|   -- 'rejected' stays for staff.
--| -id_staff_approved (nullable. who approved or rejected)
--| -approved_at       (timestamp, nullable. filled when status → 'approved' or 'rejected')
--| -rejected_reason   (nullable. required when status = 'rejected')
--| -is_gift_wish        (boolean, NOT NULL, default false. true = this row is a wish other
--|                       customers in the restaurant can gift, not a normal order. Restaurant
--|                       business type only. See GIFT WISH RULE.)
--|   -- For a wish, the existing fields mean: id_customer = the wisher (who receives it),
--|   -- id_reservation = the wisher's bill (where it is delivered).
--| -id_reservation_gifter (nullable. The bill of the customer who gifts the wish; the item is
--|                       billed here. Empty until someone gifts it. Set by the cloud from the
--|                       gifter's open join at this restaurant, never from the app.)
--| -id_customer_gifter  (uuid, nullable. The customer who gifts the wish. Set by the cloud to
--|                       auth.uid(), never from the app (CUSTOMER FROM LOGIN RULE).)
--| -created_at
--| -updated_at
--|
--|
--|
--| PRIMARY KEY (id_business, id)
--|
--| CHECK (
--|   status = 'pending'
--|   OR (status = 'approved' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL)
--|   OR (status = 'rejected' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL AND rejected_reason IS NOT NULL)
--|   OR (status = 'expired' AND id_customer_gifter IS NULL)
--|   OR (status = 'cancelled' AND id_customer_gifter IS NULL)
--| )
--|
--| CHECK (
--|   is_gift_wish = false
--|   OR (order_type = 'on_site' AND id_reservation IS NOT NULL AND quantity = 1)
--| )   -- a wish is always one item, for someone seated at an open bill
--|
--| CHECK ((id_reservation_gifter IS NULL) = (id_customer_gifter IS NULL))
--|   -- the gifter's bill and the gifter are set together, or neither
--|
--| CHECK (is_gift_wish = true OR id_customer_gifter IS NULL)
--|   -- only wishes can have a gifter
--|
--| CHECK (id_customer_gifter IS NULL OR id_customer_gifter <> id_customer)
--| CHECK (id_reservation_gifter IS NULL OR id_reservation_gifter <> id_reservation)
--|   -- nobody gifts themselves or someone at their own table (they can just order)
--|
--| UNIQUE (id_business, id_customer) WHERE is_gift_wish = true AND status = 'pending'
--|   -- one open wish per customer per restaurant at a time. Why: together with the monthly
--|   -- check this keeps "one gift per month"; without it a customer could post several wishes
--|   -- and have them all gifted the same night.
--|
--| CHECK (
--|   order_type <> 'delivery'
--|   OR (id_contact IS NOT NULL AND id_customer_location IS NOT NULL
--|       AND delivery_phone IS NOT NULL AND delivery_address IS NOT NULL)
--| )   -- a delivery order must say where to deliver and whom to call
--|
--| -- Decision: pending orders have no timeout. If the restaurant is offline they wait;
--| -- staff accept or reject them when it is back online.
--|
--|
--|
--| Status rules:
--|   - New row from PWA     → status='pending', id_staff_approved=NULL, approved_at=NULL,
--|                            only through checkout_order (CHECKOUT RULE)
--|   - Staff approve        → status='approved', id_staff_approved=<staff>, approved_at=now().
--|                            The whole order (same order_group) is approved at once by
--|                            approve_online_order, which creates the bill once and calls
--|                            fn_place_order_line per line (FEFO/FIFO). Lines staff untick are
--|                            rejected in the same action.
--|   - Staff reject         → status='rejected', id_staff_approved=<staff>, approved_at=now(),
--|                            rejected_reason required
--|   - Customer cancels     → status='cancelled', through the cloud function
--|                            cancel_pending_order(p_id_business, p_order_group):
--|                              - only the customer who ordered (id_customer = auth.uid());
--|                              - cancels ALL lines of that checkout (same order_group) together,
--|                                in one statement: UPDATE ... SET status = 'cancelled'
--|                                WHERE id_business = p_id_business AND order_group = p_order_group
--|                                AND id_customer = auth.uid() AND status = 'pending'
--|                                AND id_customer_gifter IS NULL;
--|                              - a gift wish can be cancelled the same way, but only while nobody
--|                                has gifted it (id_customer_gifter IS NULL, in the same statement).
--|                                0 rows changed: if the wish is still 'pending' with a gifter, the
--|                                customer sees "It was already gifted and can't be cancelled";
--|                                otherwise "This order can no longer be cancelled" (approved,
--|                                rejected or expired already).
--|                              Why the gifter condition in the statement: without it the UPDATE
--|                              tried to cancel a gifted wish, the table's CHECK refused it, and the
--|                              customer saw only "Something went wrong". Example: Omar gifts Sara's
--|                              cake, then Sara taps Cancel. Why id_business: every write filters by
--|                              it (BUSINESS ISOLATION RULE), even where the group number is unique.
--|                            Why: an order the customer no longer wants must not be cooked and
--|                            billed. After approval the customer calls the restaurant instead
--|                            (cancel_online_order, staff only).
--|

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
