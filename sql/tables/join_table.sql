-- join_table:
-- -id
-- -id_business
-- -id_customer
-- -id_reservation
-- -is_discharged
-- -created_at
-- -discharged_at
-- -bill_requested_at
-- -bill_request_sent_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One row per customer who joined a bill by scanning its QR code (on-site only).
--                Created only by the cloud (JOIN TABLE OWNERSHIP RULE); a join ends only through
--                fn_discharge_join_row (LEAVING RULE). Rows are kept forever: they are the proof
--                of who sat at a bill; a debt on an app customer is asked through their seat (debt_request,
--                DEBT CONFIRMED FIRST RULE).
-- USED BY:       join_reservation, leave_table, checkout_order (the caller's bill), gift wishes,
--                chat, the Customer RLS policy, the local server's debt check (read only).
-- RELATIONSHIPS:
--   reservation(id_business, id) → join_table(id_business, id_reservation)   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id              (bigint) the join number (also the handle other customers use, PERSON PICK RULE)
--   id_business     (bigint) the business
--   -id_customer (uuid, the registered Customer seated at this table. Set by the cloud join function to auth.uid(), never sent by the app, see CUSTOMER FROM LOGIN RULE)
--   id_reservation  (bigint) the bill
--   -is_discharged (this CUSTOMER left THIS table. can flip true while Reservation stays open for others. when the bill closes, fn_discharge_join_tables sets all its open join_table rows to true, see JOIN TABLE OWNERSHIP RULE)
--     Type: boolean.
--   created_at      (timestamptz)
--   discharged_at   (timestamptz)
--   -bill_requested_at    (timestamptz, nullable. When this customer last asked for the bill in the app (ask_for_bill,
--                          0184). Why on the seat: for a hybrid business the cloud copy of the bill is the shop's, and the
--                          next sync from the shop puts its own value back; here the shop PC finds the request
--                          (list_bill_requests) and marks the bill on its own database.)
--   -bill_request_sent_at (timestamptz, nullable. The request the shop PC took last (mark_bill_requests_sent): equal to
--                          bill_requested_at once taken; an older time while a newer ask still waits. Never set in cloud
--                          mode, where the bill itself is the cloud's.)
-- TRIGGERS:      trg_join_table_subscription  BEFORE INSERT → triggers/fn_require_subscription_row.sql: a customer joins a
--                table only at a business with paid time left (SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0114)
-- FUNCTIONS:     rpc/join_reservation.sql, rpc/leave_table.sql, rpc/fn_discharge_join_row.sql,
--                rpc/fn_discharge_join_tables.sql, rpc/read_bill_joins.sql, rpc/fn_bill_debts.sql, rpc/fn_ask_debt.sql, rpc/read_bill_debts.sql,
--                rpc/list_my_debt_requests.sql, rpc/ask_for_bill.sql (bill_requested_at),
--                rpc/list_bill_requests.sql and rpc/mark_bill_requests_sent.sql (the shop PC's side, 0184)
-- RULES:
--   RLS: the customer reads only their rows made since their account started (ONE LOGIN TWO APPS RULE point 4, 0082).
--   UNIQUE (id_business, id_customer) WHERE NOT is_discharged: one open table per customer at a
--     business. join_reservation also ends the customer's open joins at every other business
--     first, because a person is in one place at a time.
--   UNIQUE (id_customer) WHERE NOT is_discharged (ONE PLACE RULE, 0105): one open table per customer
--     anywhere, held by the table itself (DATABASE IS THE GATE RULE). join_reservation locks the
--     customer's own row first, so two scans at two businesses at the same moment run one after the
--     other and the second ends the first's join. Why: the per-business rule let both stay open.
--     Example: Sara scans Riva's table 5 on her phone and Adam's table 2 on her tablet in the same
--     second; she was seated at both and could order at both.
--   CHECK discharged_at set exactly when is_discharged.
--   CHECK a request is marked sent only once there is one, and never later than it (0184, NOT VALID: SAFE CONSTRAINT RULE;
--     every older row has both NULL). Why: a "sent" with no request, or ahead of it, would hide the next ask from the shop.
--   INDEX (id_business, id_reservation, id_customer) for the debt check.
--   Never hard-deleted.
--   join_table: one row per customer who joined a bill by scanning its QR code (on-site only; online
--   orders never go here, they use reservation_order_pending). Realtime is on. Rules: JOIN TABLE
--   OWNERSHIP RULE below.
--   (Replaced: older notes here said it was also for online orders and that realtime was undecided.)
--
--   why this is a cloud write table, becuase customers in order to join a table and start ordering, they need to access it even when they are using internet not only local network inside a restaurant.
--
--   PRIMARY KEY (id_business, id)
--
--   HOW A CUSTOMER JOINS A BILL:
--     1. The first customer asks a waiter. The waiter opens the bill for the table (open_bill).
--     2. On the waiter's tablet the bill has a QR icon. It shows a QR code for
--        go.fasolya.com/<organization_slug>/join/<id_reservation>/<join_token>.
--     3. The customer scans it and logs in. join_reservation creates their join_table row.
--     4. A friend who arrives later scans the same QR from the first customer's phone (the
--        customer app shows the QR of the bill they joined). No waiter needed.
--     5. When the bill is closed, the QR stops working. The next bill on that table has a
--        new join_token, so a photo of an old QR is useless.
--     (Correction: an older line here said the QR is this table's own primary key. It cannot
--     be: a join_table row only exists after the customer has joined. The QR identifies the
--     bill: id_business, id_reservation and Reservation.join_token.)
--
--   join_reservation(p_id_business, p_id_reservation, p_join_token)   -- cloud function, called by the customer app
--     1. Lock the Reservation (SELECT ... FOR UPDATE, LOCK BEFORE READ), then check it has this
--        join_token AND is_discharged = false.
--        Why the lock: in cloud mode close_bill closes the bill and its cloud trigger ends every
--        join of it inside one transaction (BILL CLOSED CLEANUP RULE); a join created at the same moment without the lock would read
--        "open", be created after the others were ended, and never be ended.
--        Not found → 'This table is not open yet, or the code is wrong. Ask the waiter,
--        or try again in a moment.' A closed bill is never found, so nobody can join it.
--        Why "try again": in hybrid mode the bill reaches the cloud through sync a few
--        seconds after the waiter opens it.
--     2. If this customer already has a join_table row for this bill, return it (scanning
--        twice is harmless).
--     3. Otherwise, first end every other open join of this customer, in this restaurant or any
--        other, with fn_discharge_join_row (LEAVING RULE below): a person is in one place at a
--        time, so scanning a new table means they left the old one. Then insert join_table
--        (id_business, id_reservation, id_customer = auth.uid()).
--        The id_customer comes from the login, never from the app (CUSTOMER FROM LOGIN RULE).
--        The UNIQUE (id_business, id_customer) WHERE is_discharged = false below keeps
--        "one open table per customer".
--     Known, harmless gap (hybrid): a bill is closed on the local server and the cloud learns
--     it through sync, normally seconds later (later if the internet is down). Until then the
--     cloud still sees the bill as open, so someone holding its QR can still join. They cannot
--     add anything: an order on a closed bill is refused at approval by fn_place_order_line
--     ('cannot add order line to discharged reservation'), and their join_table row is
--     discharged as soon as the closed bill syncs (fn_discharge_join_tables).
--
--   UNIQUE (id_business, id_customer) WHERE is_discharged = false
--     a customer can only be at ONE active table at a time.
--     when they move tables: discharge the old row (is_discharged=true) first,
--     then insert the new row (join_reservation step 3 does this).

CREATE TABLE public.join_table (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_customer    uuid        NOT NULL,
  id_reservation bigint      NOT NULL,
  is_discharged  boolean     NOT NULL DEFAULT false,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  discharged_at  timestamptz NULL,
  bill_requested_at    timestamptz NULL,
  bill_request_sent_at timestamptz NULL,
  CONSTRAINT join_table_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT join_table_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT join_table_discharged_check CHECK (is_discharged = (discharged_at IS NOT NULL)),
  -- the shop PC's note of the request it took (0184): only for a request, never ahead of it
  CONSTRAINT join_table_bill_request_check CHECK (bill_request_sent_at IS NULL OR (bill_requested_at IS NOT NULL AND bill_request_sent_at <= bill_requested_at))
);

CREATE UNIQUE INDEX join_table_one_open_idx ON public.join_table (id_business, id_customer) WHERE NOT is_discharged;
CREATE INDEX join_table_bill_customer_idx ON public.join_table (id_business, id_reservation, id_customer);
CREATE INDEX join_table_customer_idx ON public.join_table (id_customer) WHERE NOT is_discharged;
CREATE UNIQUE INDEX join_table_one_place_idx ON public.join_table (id_customer) WHERE NOT is_discharged;   -- ONE PLACE RULE (0105)
