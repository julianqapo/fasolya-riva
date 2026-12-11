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
-- -bill_requested_at
-- -bill_print_at
-- -receipt_print_at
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
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id             (bigint) the bill number
--   id_business    (bigint) the business
--   -order_type (ENUM: 'on_site', 'takeaway', 'delivery'. How the customer receives the order:
--                on_site = served at the business (at a table, in a room, at the counter, in the
--                clinic); takeaway = picked up; delivery = brought to an address. Business-type
--                neutral on purpose: the screen shows each type's own word through translation keys
--                ("Dine in" for a restaurant, "In store" for a retailer, "In-house" for a hotel,
--                "In clinic" for a clinic), and business-types/<type>.ts decides which of the three
--                a type offers (e.g. a clinic: on_site only).
--                (Replaced: the value was called 'dine_in', a restaurant-only word that fits no
--                counter sale, hotel stay or clinic visit.))
--   -id_place        (nullable. NULL = the bill has no place: takeaway, delivery, or a business
--                                type without tables, e.g. a retailer's checkout, or a booking's
--                                deposit bill until the guest arrives (BOOKING DEPOSIT RULE). The kind
--                                of order is always read from order_type, never guessed from this field.)
--     Type: bigint.
--   -id_booking      (nullable. FOREIGN KEY (id_business, id_booking) → booking(id_business, id).
--                     Set only by open_booking_bill: this bill holds that booking's deposit
--                     (BOOKING DEPOSIT RULE). NULL on every other bill. Never changes.)
--     Type: bigint.
--   -total         (numeric(19,3) cache, BASE currency, NOT NULL, default 0. written ONLY by fn_reservation_apply_line:
--                   + ROUND(quantity * price_sell) when a reservation_order row is added,
--                   − the same amount when that row is cancelled (is_deleted false → true).
--                   truth = SUM of ROUND(quantity * price_sell) of the bill's active lines, 0 with none)
--   -final_total   (numeric(19,3) cache, BASE currency, NOT NULL, default 0. written ONLY by fn_reservation_apply_line and
--                   fn_reservation_recompute_discount triggers.
--                   truth = discount_applied(total, reservation_discount) — see DISCOUNT CALCULATION section)
--   -profit        (numeric(19,3) cache, BASE currency, NOT NULL, default 0. written ONLY by fn_reservation_apply_line,
--                   the same way as total, with ROUND(quantity * price_sell) − ROUND(quantity * price_buy) per line.
--                   truth = total − SUM of ROUND(quantity * price_buy) of the active lines)
--   -final_profit  (numeric(19,3) cache, BASE currency, NOT NULL, default 0. truth = final_total − the same cost)
--     Why NOT NULL, default 0, and add / subtract per line: a new bill starts at 0, and a
--     money check that compares with an empty value gets no answer and lets the action
--     through. Example: table 4's only line, a 25,000 shisha (reservation_order.quantity 1,
--     price_sell 25,000), is paid (reservation.paid 25,000), then cancelled. Subtracting it
--     leaves reservation.final_total at 0, so the closing check sees paid 25,000 > 0 and
--     refuses until the money is refunded. (Replaced: these columns had no default, and the
--     trigger added up every active line again on each change; with no active line left the
--     sum was empty, not 0, and the overpay and closed-bill checks let everything through.)
--   -paid (numeric(19,3) cache, BASE currency, NOT NULL, default 0. What has been paid on this bill:
--          SUM(amount_in_base_currency) of its 'payment', 'refund', 'write_off' and 'debt' rows,
--          cancellation rows included. Written ONLY by fn_reservation_recompute_paid; the app
--          never writes it (PAID FLAG RULE). debt_payment is not in it: paying a debt later
--          does not change the closed bill.)
--   -is_paid (boolean cache. written ONLY by fn_reservation_set_is_paid, the bill row's own trigger (PAID FLAG RULE). functions and app never write it.
--             truth = (final_total - paid) <= 0.
--             A discharged reservation is always is_paid = true; is_discharged can only flip to true when final_total - paid is <= 0)
--   -is_discharged (boolean cache. written ONLY by close_bill function. app never writes)
--   discharged_at  (timestamptz) when it closed
--   -join_token (uuid, NOT NULL, DEFAULT gen_random_uuid(). A random code created
--                automatically when the bill is opened. Shown only inside the join QR code,
--                see join_table "HOW A CUSTOMER JOINS A BILL".)
--     Why: bill ids are counting numbers (1234, 1235 ...). If the QR held only the id,
--     a customer on bill 1234 could type 1235 and join table 4's open bill from their
--     seat, see it, and order on it. The random code cannot be guessed, and every new
--     bill gets a new one, so an old QR never works again.
--     It never changes while the bill is open: sharing it is how guests invite friends
--     (JOIN CODE RULE, a feature, do not re-open as an issue).
--     It syncs like every other Reservation column. It has a DEFAULT, so it follows
--     the "new synced column is nullable or has a DEFAULT" rule.
--   -bill_requested_at (nullable. When someone asked for the bill: the waiter (set_bill_request) or a customer seated at
--     it in the app (ask_for_bill, cloud). NULL = nobody asked. Cleared by trg_reservation_clear_bill_request as soon as
--     the bill is paid in full or closed. The Floor shows such a table as "Wants bill" (owner, 2026-11-27).
--     Why: a waiter sees at a glance which table is waiting to pay. Example: table 3 asks for the bill; the Floor shows
--     it "Wants bill" in raspberry until the cashier takes the money.
--     Hybrid: the customer's request is saved on the cloud copy only (SYNC LOCK GUARD exception for this one field); the
--     shop's own copy wins on the next sync (owner's decision, 2026-11-27; pending-issues.md: the local server must copy
--     it down). Nullable, so it follows the "new synced column is nullable or has a DEFAULT" rule.)
--     Type: timestamptz.
--   -bill_print_at (nullable, 0241. The bill waits for the bills printer since then (BILL PRINT RULE): set by
--     trg_reservation_print_wait when someone asks for the bill (bill_requested_at from empty to set) and the business has a
--     bills printer, or by print_bill_again; back to NULL once the shop PC printed it (mark_bill_printed, compare-and-set on
--     this time), when nobody asks any more (paid in full, the waiter cleared it), when the bill closes, or when no printer
--     prints bills any more. Only on an open bill (CHECK). Synced, so a shop PC that takes over finds what still waits.
--     Why: the customer sees on paper how much to pay. Example: table 4 asks in the app; the counter's printer prints
--     "Bill — Table 4: 45,000 IQD" and the waiter brings it.)
--     Type: timestamptz.
--   -receipt_print_at (nullable, 0241. The receipt waits for the bills printer since then: set when the bill closes with
--     something on it and the business has a bills printer, or by print_bill_again; cleared as bill_print_at. Only on a
--     closed bill (CHECK). Why: the customer keeps what they paid for, how (cash, card, the debt in their name) and what
--     was forgiven.)
--     Type: timestamptz.
--   -created_at
--     Type: timestamptz.
--   -updated_at (check when was the last order but not as reliable as checking the actual order)
--     Type: timestamptz.
-- TRIGGERS:
--   trg_reservation_subscription  BEFORE INSERT, skips sync pushes → triggers/fn_require_subscription_row.sql (on the cloud, a new
--                 row only for a business with paid time left: SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0113)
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
--   trg_reservation_place_available  BEFORE INSERT OR UPDATE OF id_place → triggers/fn_reservation_place_available.sql:
--                                      an open bill only on an available place (DATABASE IS THE GATE RULE, 0068)
--   trg_reservation_clear_bill_request BEFORE UPDATE → triggers/fn_reservation_clear_bill_request.sql: bill_requested_at
--                                      back to NULL once the bill is paid in full or closed (0125), sync pushes included
--   trg_reservation_print_wait  BEFORE UPDATE, skips sync pushes → triggers/fn_reservation_print_wait.sql: the bill or the
--                                      receipt waits for the bills printer (BILL PRINT RULE, 0241)
--   trg_reservation_end_booking AFTER UPDATE OF is_discharged, skips sync pushes → triggers/fn_reservation_end_booking.sql:
--                                      a booking's deposit bill closing ends a pending booking (BOOKING ENDS WITH ITS BILL
--                                      RULE, 0282)
-- FUNCTIONS:     rpc/open_bill.sql, rpc/open_booking_bill.sql, rpc/mark_booking_arrived.sql, rpc/set_bill_request.sql,
--                rpc/ask_for_bill.sql (cloud), rpc/move_bill.sql (id_place, 0125),
--                rpc/close_bill.sql, rpc/approve_online_order.sql, the corrections, rpc/get_my_bill.sql,
--                rpc/read_costs.sql (reads profit, final_profit); rpc/list_bookings.sql, rpc/list_closed_bills.sql (read);
--                rpc/print_bill_again.sql, rpc/mark_bill_printed.sql, rpc/fn_bill_prints.sql, rpc/set_printer.sql,
--                rpc/remove_printer.sql, rpc/fn_mark_closed_bills_printed.sql, rpc/list_print_problems.sql (the print waits, 0241)
-- RULES:
--   Columns: logins do not read profit or final_profit from the table (COST READ RULE, 0104); the owner and
--     view_reports read them through read_costs('bill', ids). A column added later is added to the table's SELECT
--     list for logins in the same migration.
--   Money caches NOT NULL DEFAULT 0. A closed bill always balances (CLOSED BILL BALANCE RULE);
--     paid never ends an action below 0.
--   CHECK discharged_at set exactly when is_discharged.
--   Never hard-deleted (two delete-blocking triggers, and no DELETE privilege).
--   #activate realtime database for this table
--
--   PRIMARY KEY (id_business, id)
--
--   UNIQUE (id_business, id_place) WHERE is_discharged = false AND id_place IS NOT NULL
--     one open bill per table, room or counter spot; open_bill relies on it.
--     Why: two waiters opening table 5 at the same moment would create two bills. Dishes go
--     on both, the cashier closes one, and the other one's food is never paid. Bills with no
--     place (takeaway, delivery, a retailer's checkout) are not limited.
--
--   UNIQUE (id_business, id_booking) WHERE id_booking IS NOT NULL
--     one deposit bill per booking; open_booking_bill relies on it.
--     Why: two staff taking the same guest's deposit at the same moment would open two bills,
--     and at check-in one deposit would be on a bill nobody looks at.
--
--   Trigger:
--
--     trg_reservation_block_delete (BEFORE DELETE ON Reservation)
--       ALWAYS raises:
--       RAISE EXCEPTION
--         'Reservation %.% is a bill with money attached and cannot be deleted. '
--         'Discharge it via close_bill (with refund / write_off / debt rows) '
--         'instead.',
--         OLD.id_business, OLD.id
--         USING ERRCODE = 'check_violation';
--
--     trg_reservation_block_orphan_children (BEFORE DELETE ON Reservation)
--       Belt + suspenders. If someone disables trg_reservation_block_delete
--       via ALTER TABLE ... DISABLE TRIGGER, this one still blocks any
--       DELETE that would orphan money. Kept as a separate trigger so
--       disabling one does not disable the other by accident.
--       IF EXISTS (SELECT 1 FROM reservation_transaction
--                  WHERE id_business = OLD.id_business AND id_reservation = OLD.id)
--       OR EXISTS (SELECT 1 FROM reservation_order
--                  WHERE id_business = OLD.id_business AND id_reservation = OLD.id)
--       OR EXISTS (SELECT 1 FROM invoice  -- safety: no invoice should reference this
--                  WHERE 1 = 0)          -- placeholder; no FK today
--       THEN
--          RAISE EXCEPTION
--            'Reservation %.% has dependent rows and cannot be deleted',
--            OLD.id_business, OLD.id
--            USING ERRCODE = 'check_violation';
--       END IF;

CREATE TABLE public.reservation (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  order_type    public.order_type NOT NULL,
  id_place      bigint      NULL,
  id_booking    bigint      NULL,
  total         numeric(19,3)      NOT NULL DEFAULT 0,
  final_total   numeric(19,3)      NOT NULL DEFAULT 0,
  profit        numeric(19,3)      NOT NULL DEFAULT 0,
  final_profit  numeric(19,3)      NOT NULL DEFAULT 0,
  paid          numeric(19,3)      NOT NULL DEFAULT 0,
  is_paid       boolean     NOT NULL DEFAULT true,
  is_discharged boolean     NOT NULL DEFAULT false,
  discharged_at timestamptz NULL,
  join_token    uuid        NOT NULL DEFAULT gen_random_uuid(),
  bill_requested_at timestamptz NULL,
  bill_print_at timestamptz NULL,      -- 0241: the bill waits for the bills printer (BILL PRINT RULE)
  receipt_print_at timestamptz NULL,   -- 0241: the receipt waits for the bills printer
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_place_fkey FOREIGN KEY (id_business, id_place)
    REFERENCES public.place (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_booking_fkey FOREIGN KEY (id_business, id_booking)
    REFERENCES public.booking (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discharged_check CHECK (is_discharged = (discharged_at IS NOT NULL)),
  -- 0241, added NOT VALID (SAFE CONSTRAINT RULE): a bill prints only while open, a receipt only once closed
  CONSTRAINT reservation_bill_print_check CHECK (bill_print_at IS NULL OR NOT is_discharged),
  CONSTRAINT reservation_receipt_print_check CHECK (receipt_print_at IS NULL OR is_discharged)
);

CREATE UNIQUE INDEX reservation_open_place_idx ON public.reservation (id_business, id_place)
  WHERE NOT is_discharged AND id_place IS NOT NULL;
CREATE UNIQUE INDEX reservation_booking_idx ON public.reservation (id_business, id_booking)
  WHERE id_booking IS NOT NULL;
CREATE INDEX reservation_created_idx ON public.reservation (id_business, created_at);
-- 0241: what waits for the bills printer, read every few seconds by the shop PC (fn_bill_prints)
CREATE INDEX reservation_print_wait_idx ON public.reservation (id_business)
  WHERE bill_print_at IS NOT NULL OR receipt_print_at IS NOT NULL;

-- bill_requested_at: readable by logins like the bill's other columns (0125; a column grant does not cover new columns)
GRANT SELECT (bill_requested_at) ON public.reservation TO authenticated;
