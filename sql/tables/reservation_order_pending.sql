-- reservation_order_pending:
-- -id
-- -id_business
-- -id_reservation
-- -order_group
-- -order_type
-- -id_product
-- -quantity
-- -price_shown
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
--                set_pending_order_status (the local server, hybrid only, 0078; refuses 'approved' during a mode switch, 0443), switch_step (the switch to cloud
--                approves the orders already on a bill, 0078), the waiting-orders screen; in hybrid the shop PC
--                reads it here with its device token for that screen and for the APPROVAL CHECK
--                (shop-pc/server/src/cloud/orders.ts, reservation_order_pending_server_read).
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_order_pending(id_business, id_reservation)
--     and (id_business, id_reservation_gifter)
--   product(id_business, id) → reservation_order_pending(id_business, id_product)
--   staff(id_business, id) → reservation_order_pending(id_business, id_staff_approved)
--   reservation_order.id_reservation_order_pending holds this row's id (no foreign key)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                     (bigint) row number
--   id_business            (bigint) the business
--   -id_reservation (nullable. The bill this line belongs to. Set for an on-site customer who
--                    joined a table: checkout_order takes it from the caller's own open join at
--                    this business, never from the app (CHECKOUT RULE). EMPTY for a new delivery
--                    or takeaway order: the bill is created when staff approve it.)
--     Why nullable: a new online order has no bill yet, and the customer cannot create
--     one, because the cloud copy of a hybrid business is read-only (SYNC LOCK GUARD).
--     Type: bigint.
--   -order_group (uuid, NOT NULL. Created by checkout_order (gen_random_uuid()) once per checkout
--                 and stored on every line of that checkout; the app gets it back to show and
--                 cancel the order, never sends it (CHECKOUT RULE).)
--     Why: one checkout (burger, fries, drink) arrives as several pending rows, one per
--     product. Approving them must put all of them on ONE bill, not one bill each. The
--     approval uses order_group to find the lines of the same checkout (see
--     fn_place_order_line, "bill for a new online order").
--   -order_type (ENUM: 'on_site', 'takeaway', 'delivery'. The type of the bill this order goes on:
--                for a new delivery / takeaway order, approval creates the bill with this type
--                (Reservation.order_type); for an on-site customer who joined a table it is 'on_site'.)
--     ORDER TYPE RULE (closed decision): order_type lives on the bill (Reservation) and, before
--     a bill exists, on this pending row. Bill lines (reservation_order) have none.
--     Why: one bill reaches the customer one way (at the table, picked up, or delivered), and
--     order tracking depends on it. A type per line could say 'delivery' on an on-site bill with
--     no address and no tracking, and nobody could tell which is true.
--     One item to go on an on-site bill (a family takes a cake home) is a note on that line,
--     "to go", usually a saved shortcut_order note; it prints on the kitchen ticket.
--   id_product             (bigint) the product
--   -quantity (NUMERIC(14,3), > 0, in Product.unit. Whole numbers for 'piece' (0366, UNIT RULE;
--              trg_reservation_order_pending_quantity_whole); decimals allowed for 'kg' and 'litre'.)
--   -price_shown (numeric(19,3), base currency, per unit. The price the person who pays was shown: the product's
--                 product_price.price when the order was placed, or for a gift wish when someone gifted it.
--                 Filled only by trg_reservation_order_pending_price, never by a function or the app; it never
--                 changes otherwise. SHOWN PRICE RULE.)
--     Why: the line is billed at the price when staff approve it. Without this, nothing showed what the customer
--     agreed to. Example: Sara orders two shawarmas at 5,000 at 19:00, the owner raises them to 6,000 at 19:10, and
--     at 19:12 her bill would say 12,000. Now approval compares, and refuses with PRICE_CHANGED.
--   note                   (text)
--   -id_customer (uuid, nullable. the registered customer who ordered from the app. Set by checkout_order to auth.uid(), never sent by the app, see CUSTOMER FROM LOGIN RULE)
--   -id_contact            (nullable. customer_contact.id, the phone to call. Required when
--                           order_type = 'delivery'. Chosen by the customer at checkout;
--                           checkout_order refuses one that is not the caller's own.)
--     Type: bigint.
--   -id_customer_location  (nullable. customer_location.id, the delivery address. Required when
--                           order_type = 'delivery'. Chosen by the customer at checkout;
--                           checkout_order refuses one that is not the caller's own.)
--     NO FOREIGN KEY on id_contact and id_customer_location (closed decision, 2026-11-22): the
--     order keeps its own text copy (delivery_phone, delivery_address), so the customer may
--     remove a saved phone or address while the order waits. A foreign key would refuse that.
--     Why on the pending row: approval creates customer_order_tracking, which needs the
--     phone and address for a delivery. Only the customer knows them, and the pending
--     row is the only thing the customer writes.
--     Type: bigint.
--   -delivery_phone    (varchar, nullable. The phone as text, copied from customer_contact by
--                       checkout_order when the order is placed. Required when
--                       order_type = 'delivery'. The customer app never sends the text itself.)
--     '[erased]' after the customer deletes their account (CUSTOMER ACCOUNT DELETION RULE).
--   -delivery_address  (text, nullable. The address as one text (country, province, city with its
--                       Arabic name, street, unit number: CITY LIST RULE, 0118), copied from customer_location by checkout_order
--                       when the order is placed. Required when order_type = 'delivery'.)
--     Why copied at checkout and not looked up at approval: (1) approval then needs ONE
--     read (the pending rows) instead of three; (2) if the customer edits or deletes that
--     saved address while the order waits, the order still has the address it was placed
--     with, so approval never fails and the driver goes where the customer asked.
--     '[erased]' after the customer deletes their account (CUSTOMER ACCOUNT DELETION RULE).
--   -status (ENUM: 'pending', 'approved', 'rejected', 'expired', 'cancelled')
--     'expired' = nobody answered a normal app order within 30 minutes (WAITING ORDER TIMEOUT RULE), or its bill
--     closed before it was approved: a normal app order still waiting on a
--     table's bill, or a gift wish nobody gifted (BILL CLOSED, ORDERS WAITING)
--     (GIFT WISH RULE), or its customer left that table first (Leave table, another table, account deletion) and it
--     was not on the bill yet (LEAVING RULE, 0098).
--     'cancelled' = the CUSTOMER cancelled while it was still waiting (cancel_pending_order).
--     That customer may set it back to 'pending' (restore_cancelled_order). Staff cannot. It then counts as sent at that
--     moment: created_at becomes now, so it waits a fresh 30 minutes (SENT AGAIN IS SENT NOW, 0245).
--     'rejected' stays for staff.
--   -id_staff_approved (nullable. who approved or rejected)
--     Type: bigint.
--   -approved_at       (timestamp, nullable. filled when status → 'approved' or 'rejected')
--   -rejected_reason   (nullable. required when status = 'rejected')
--     Type: text.
--   -is_gift_wish        (boolean, NOT NULL, default false. true = this row is a wish other
--                         customers in the restaurant can gift, not a normal order. Restaurant
--                         business type only. See GIFT WISH RULE.)
--     For a wish, the existing fields mean: id_customer = the wisher (who receives it),
--     id_reservation = the wisher's bill (where it is delivered).
--   -id_reservation_gifter (nullable. The bill of the customer who gifts the wish; the item is
--                         billed here. Empty until someone gifts it. Set by the cloud from the
--                         gifter's open join at this restaurant, never from the app.)
--     Type: bigint.
--   -id_customer_gifter  (uuid, nullable. The customer who gifts the wish. Set by the cloud to
--                         auth.uid(), never from the app (CUSTOMER FROM LOGIN RULE).)
--   created_at, updated_at (timestamptz). created_at = when the customer sent it: at checkout, or the moment they sent it
--     again (0245). The 30-minute expiry and the staff app's minutes left count from it.
-- TRIGGERS:      trg_reservation_order_pending_available  BEFORE INSERT → triggers/fn_reservation_order_pending_available.sql:
--                only for a business that is not closed and a product the menu shows: active, not removed, in a menu section
--                that is not removed (BUSINESS_CLOSED, PRODUCT_UNAVAILABLE; DATABASE IS THE GATE RULE, 0085)
--                trg_reservation_order_pending_subscription  BEFORE INSERT → triggers/fn_require_subscription_row.sql: only for a business with
--                paid time left (SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0114)
--                trg_reservation_order_pending_guard  BEFORE UPDATE → triggers/fn_reservation_order_pending_guard.sql: a
--                final status never changes, except the customer who cancelled may set cancelled back to pending, which sets created_at to now (0245); a gifter is never replaced (DATABASE IS THE GATE RULE, 0069)
--                trg_reservation_order_pending_price  BEFORE INSERT OR UPDATE → triggers/fn_reservation_order_pending_price.sql:
--                fills price_shown with the current price when the row is made and when a wish is gifted; keeps it
--                otherwise (SHOWN PRICE RULE, 0073)
--                trg_reservation_order_pending_push  AFTER INSERT (a waiting order, not a gift wish) →
--                triggers/fn_reservation_order_pending_push.sql: queues "new online order" for staff (PUSH RULE, 0150)
--                trg_reservation_order_pending_limit  AFTER INSERT and trg_reservation_order_pending_limit_again  AFTER UPDATE (an
--                order sent again) → triggers/fn_reservation_order_pending_limit.sql: at most 3 takeaway and delivery orders of one
--                customer waiting, and 10 sent in 30 minutes (TOO_MANY_ORDERS, ORDER FLOOD RULE, 0395)
--                trg_reservation_order_pending_quantity_whole  BEFORE INSERT OR UPDATE OF quantity →
--                triggers/fn_quantity_whole_piece.sql: a piece product's quantity is a whole number (QUANTITY_WHOLE,
--                UNIT RULE, 0367)
-- FUNCTIONS:     rpc/checkout_order.sql, rpc/cancel_pending_order.sql, rpc/restore_cancelled_order.sql, rpc/create_gift_wish.sql,
--                rpc/list_gift_wishes.sql, rpc/gift_wish.sql, rpc/approve_online_order_cloud.sql,
--                rpc/set_pending_order_status.sql, rpc/switch_step.sql, rpc/fn_discharge_join_tables.sql,
--                rpc/delete_customer_account.sql, rpc/push_batch.sql (reads the order's kind for the notification)
-- RULES:
--   CHECK note of at most 500 characters (INPUT SIZE RULE, 0083, NOT VALID). Why: the customer types it and it prints on
--     the kitchen ticket; a note of a million characters would slow the waiting-orders screen and waste the printer's paper.
--   RLS: the customer reads only their rows made since their account started (ONE LOGIN TWO APPS RULE point 4, 0082).
--   RLS: staff read it only with online_orders, the owner always (DELIVERY READ RULE, 0053). Why: a delivery
--     order holds the customer's phone and home address.
--   CHECK price_shown set and >= 0 (0073, NOT VALID: SAFE CONSTRAINT RULE). Why: approval compares it; an empty one
--     would let a changed price through.
--   CHECK quantity a real number (not NaN or ±Infinity). Why: NaN orders above every number, so it passes
--     every "> 0" check. Example: damage of NaN cans made the stock NaN, and then 50,000 cans sold from 10 (0039).
--   Never hard-deleted: it is the history of the order.
--   This table will be used to hold pending orders from customers because their orders goes to the cloud database, the restaurant operates offline first, and the source of truth is the local database on the premise, that is why these orders can not go directly to (reservation_order) because that table has trigger functions, and it effects the money movement and product quantity, and in case the restaurant lost internet connection, but the customer still have internet and can place order, their order does not ruin the database because someone from the inside has to approve it. Image if a customer made an order and the resuratn did not have internet connection, and the restaurant checked out that table, and the next day when he had internet connection, he would notice change in his calculation, so this will act as a safe guard, ensure online users can still order, but they need approval from inside to ensure that record reached the source of truth database.
--
--   PRIMARY KEY (id_business, id)
--
--   CHECK (
--     status = 'pending'
--     OR (status = 'approved' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL)
--     OR (status = 'rejected' AND id_staff_approved IS NOT NULL AND approved_at IS NOT NULL AND rejected_reason IS NOT NULL)
--     OR (status = 'expired' AND id_customer_gifter IS NULL)
--     OR (status = 'cancelled' AND id_customer_gifter IS NULL)
--   )
--
--   CHECK (
--     is_gift_wish = false
--     OR (order_type = 'on_site' AND id_reservation IS NOT NULL AND quantity = 1)
--   )   -- a wish is always one item, for someone seated at an open bill
--
--   CHECK ((id_reservation_gifter IS NULL) = (id_customer_gifter IS NULL))
--     the gifter's bill and the gifter are set together, or neither
--
--   CHECK (is_gift_wish = true OR id_customer_gifter IS NULL)
--     only wishes can have a gifter
--
--   CHECK (id_customer_gifter IS NULL OR id_customer_gifter <> id_customer)
--   CHECK (id_reservation_gifter IS NULL OR id_reservation_gifter <> id_reservation)
--     nobody gifts themselves or someone at their own table (they can just order)
--
--   UNIQUE (id_business, id_customer) WHERE is_gift_wish = true AND status = 'pending'
--     one open wish per customer per restaurant at a time. Why: together with the monthly
--     check this keeps "one gift per month"; without it a customer could post several wishes
--     and have them all gifted the same night.
--
--   CHECK (
--     order_type <> 'delivery'
--     OR (id_contact IS NOT NULL AND id_customer_location IS NOT NULL
--         AND delivery_phone IS NOT NULL AND delivery_address IS NOT NULL)
--   )   -- a delivery order must say where to deliver and whom to call
--
--   Timeout: a normal app order nobody answers within 30 minutes expires (WAITING ORDER TIMEOUT RULE, 0045); a gift
--   wish waits until its bill closes or the wisher leaves (GIFT WISH RULE).
--   (Replaced 2026-11-23, owner's decision: "pending orders have no timeout; if the restaurant is offline they wait",
--   left over from before 0045.)
--
--   Status rules:
--     - New row from PWA     → status='pending', id_staff_approved=NULL, approved_at=NULL,
--                              only through checkout_order (CHECKOUT RULE)
--     - Staff approve        → status='approved', id_staff_approved=<staff>, approved_at=now().
--                              The whole order (same order_group) is approved at once by
--                              approve_online_order, which creates the bill once and calls
--                              fn_place_order_line per line (FEFO/FIFO). Lines staff untick are
--                              rejected in the same action.
--     - Staff reject         → status='rejected', id_staff_approved=<staff>, approved_at=now(),
--                              rejected_reason required
--     - Customer cancels     → status='cancelled', through the cloud function
--                              cancel_pending_order(p_id_business, p_order_group):
--                                - only the customer who ordered (id_customer = auth.uid());
--                                - cancels ALL lines of that checkout (same order_group) together,
--                                  in one statement: UPDATE ... SET status = 'cancelled'
--                                  WHERE id_business = p_id_business AND order_group = p_order_group
--                                  AND id_customer = auth.uid() AND status = 'pending'
--                                  AND id_customer_gifter IS NULL;
--                                - a gift wish can be cancelled the same way, but only while nobody
--                                  has gifted it (id_customer_gifter IS NULL, in the same statement).
--                                  0 rows changed: if the wish is still 'pending' with a gifter, the
--                                  customer sees "It was already gifted and can't be cancelled";
--                                  otherwise "This order can no longer be cancelled" (approved,
--                                  rejected or expired already).
--                                Why the gifter condition in the statement: without it the UPDATE
--                                tried to cancel a gifted wish, the table's CHECK refused it, and the
--                                customer saw only "Something went wrong". Example: Omar gifts Sara's
--                                cake, then Sara taps Cancel. Why id_business: every write filters by
--                                it (BUSINESS ISOLATION RULE), even where the group number is unique.
--                              Why: an order the customer no longer wants must not be cooked and
--                              billed. After approval the customer calls the restaurant instead
--                              (cancel_online_order, staff only).

CREATE TABLE public.reservation_order_pending (
  id                    bigserial     NOT NULL,
  id_business           bigint        NOT NULL,
  id_reservation        bigint        NULL,
  order_group           uuid          NOT NULL,
  order_type            public.order_type NOT NULL,
  id_product            bigint        NOT NULL,
  quantity              numeric(14,3) NOT NULL,
  price_shown           numeric(19,3)        NULL,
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
        AND delivery_phone IS NOT NULL AND delivery_address IS NOT NULL)),
  -- *_finite: a real number. NaN orders above every number, so it passes every "> 0" check (REQUEST VALIDATION RULE)
  CONSTRAINT reservation_order_pending_quantity_finite CHECK (quantity <> 'NaN'::numeric AND quantity <> 'Infinity'::numeric AND quantity <> '-Infinity'::numeric),
  -- SHOWN PRICE RULE (0073): every waiting line keeps the price its payer was shown
  CONSTRAINT reservation_order_pending_price_shown_check CHECK (price_shown IS NOT NULL AND price_shown >= 0),
  -- INPUT SIZE RULE (0083, NOT VALID: SAFE CONSTRAINT RULE): the customer types it; it prints on the kitchen ticket
  CONSTRAINT reservation_order_pending_note_check CHECK (pg_catalog.char_length(note) <= 500)
);

CREATE UNIQUE INDEX reservation_order_pending_one_wish_idx ON public.reservation_order_pending (id_business, id_customer)
  WHERE is_gift_wish AND status = 'pending';
CREATE INDEX reservation_order_pending_group_idx ON public.reservation_order_pending (id_business, order_group);
CREATE INDEX reservation_order_pending_waiting_idx ON public.reservation_order_pending (id_business, created_at)
  WHERE status = 'pending';
CREATE INDEX reservation_order_pending_customer_idx ON public.reservation_order_pending (id_customer);
