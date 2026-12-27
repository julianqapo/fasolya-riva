-- reservation_transaction:
-- -id
-- -id_business
-- -id_reservation
-- -id_currency
-- -exchange_rate
-- -type
-- -payment_method
-- -is_change
-- -id_payment_transaction
-- -amount
-- -amount_in_base_currency
-- -id_business_customer
-- -id_staff
-- -id_reversed_transaction
-- -id_corrected_transaction
-- -id_debt_request
-- -note
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Every money event on a bill: payments, refunds, change given back, write-offs,
--                debts, debt payments, forgiven debts, tips, and overpayments (0424). Append-only: a mistake is undone by a
--                cancellation row and corrected by a copy (REVERSAL RULE, CORRECTIONS).
-- USED BY:       payment screens (record_payment, record_debt_payment, close_bill: 'take_payment';
--                cancel_transaction: 'cancel_payment'; the corrections: 'corrections'); drawer,
--                debt and sales reports.
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_transaction(id_business, id_reservation)
--   currency, business_customer, staff (id_business, id_x)
--   reservation_transaction(id_business, id) → itself (id_payment_transaction for change,
--     id_reversed_transaction one-to-one, id_corrected_transaction)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                        (bigint) row number
--   id_business               (bigint) the business
--   -id_reservation (NOT NULL. The bill. A 'debt_payment' row points to the bill whose debt it
--                    pays, so every payment shows what it was for (DEBT RULE).)
--     Type: bigint.
--   -id_currency (FOREIGN KEY, NOT NULL. always set by the app to the payment currency, never NULL. On a cancellation row the trigger copies it from the original instead, see REVERSAL RULE)
--     Type: bigint.
--   -exchange_rate (NUMERIC(30, 15), NOT NULL, > 0. Set by trg_reservation_transaction_fill_base from fn_current_rate; the app never sends it (EXCHANGE RATE RULE). On a cancellation row it is the original's rate, see REVERSAL RULE)
--   -type (ENUM: 'payment', 'refund', 'write_off', 'debt', 'debt_payment', 'debt_write_off', 'tip', 'overpayment')
--       payment = customer paid for this bill (cash, card or transfer: payment_method)
--       refund = we gave money back
--       write_off = we forgave the remainder, nobody owes it. Negative only when MONEY BACK takes back what was forgiven
--       debt = a business_customer (registered or not) takes the unpaid remainder to pay later (no money moves). Negative when a returned item or a refund takes value off that debt (MONEY BACK)
--       debt_payment = that business_customer pays back all or part of what they owe (money comes in: payment_method)
--       debt_write_off = we forgive all or part of what a business_customer owes (no money moves, DEBT RULE). Negative only when MONEY BACK takes back what was forgiven of a returned bill's debt
--       tip = money the customer leaves for the staff; never part of the bill (TIP RULE)
--       overpayment = money received above a settled bill/debt (positive, e.g. late online payment or revalued debt payment) or returned to the customer (negative, refund_overpayment); never part of reservation.paid or sales reports (0424)
--   -payment_method (ENUM: 'cash', 'card', 'transfer'. Required for 'payment', 'refund', 'debt_payment', 'tip' and 'overpayment'; NULL for 'write_off', 'debt' and 'debt_write_off'. Sent by the app; a cancellation row copies the original's, see PAYMENT METHOD RULE)
--   -is_change (boolean, NOT NULL, default false. true only on a row that is change handed back, always cash (CHANGE GIVEN BACK RULE): a 'refund' row with a bill payment, or a negative 'debt_payment' row with a debt payment (0258), of the same customer and bill. Reports count these as change, never as refunds. A cancellation row copies the original's.)
--   -id_payment_transaction (nullable. Set only on a change row (is_change = true): the 'payment' row (or the
--                'debt_payment' row, 0258) of the same bill this change was handed back with. FOREIGN KEY (id_business,
--                id_payment_transaction) → reservation_transaction(id_business, id). Change exists
--                only in a currency other than the payment's: in the same currency the payment is
--                saved net, with no change row (CHANGE GIVEN BACK RULE). A cancellation row copies
--                the original's.)
--     Why: the change belongs to its payment and must go with it. cancel_transaction on the
--     payment cancels the change rows that point to it, in the same call. Example: a $50
--     payment with 500 IQD change saved on the wrong bill is removed in one call; without the
--     link, cancelling the payment alone would leave the 500 IQD change on the bill.
--     Type: bigint.
--   -amount (numeric(19,3), never 0. For normal rows: refund is negative; debt, write_off and debt_write_off are positive (or negative when MONEY BACK takes value back off them); all other types are positive. For cancellation rows: the opposite sign of the row it cancels. CHECK enforces this. Never use the sign to mean debt)
--   -amount_in_base_currency (numeric(19,3), converted amount in the tenant's base currency. Filled by trg_<table>_fill_base, rounded (see ROUNDING RULE). The app never sends it.)
--   -id_business_customer (nullable. who owes the money. REQUIRED when type is debt, debt_payment or debt_write_off, null for all other types.)
--     Type: bigint.
--   -id_staff (nullable. the staff member who received or recorded the money. this is what feeds the staff balance. On a cancellation row it is the ORIGINAL row's staff member, see REVERSAL RULE)
--     Type: bigint.
--   -id_reversed_transaction (nullable. if this row cancels a mistake, it points to the row it cancels. A cancellation row must have the same type, the same id_reservation, and the amount x -1 of the original. A trigger fills these in automatically, the cashier only says "cancel row X")
--     Type: bigint.
--   -id_corrected_transaction (nullable. Set only by correct_transaction: this row replaces that cancelled row with the right payment_method, business customer, currency or amount. FOREIGN KEY (id_business, id_corrected_transaction) → reservation_transaction(id_business, id). When the currency and amount are the same as that row's, trg_reservation_transaction_fill_base copies its rate and base amount, so the bill's paid ends exactly where it was; when only the amount differs, it keeps that rate (CORRECTION RATE RULE, 0271), and in another currency it is converted at today's rate; correct_transaction settles any gap on a closed bill (CLOSED BILL BALANCE RULE))
--     Type: bigint.
--   -id_debt_request (nullable, 0235. On a debt put on a customer with the app: the debt request they confirmed
--     (debt_request.id, cloud only, so no foreign key: the same plain id on both servers). Only a positive debt that is not
--     a cancellation names one (CHECK), and one request makes one debt (UNIQUE). DEBT CONFIRMED FIRST RULE)
--     Type: bigint.
--   note                      (text)
--   created_at                (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_reservation_transaction_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_reservation_transaction_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_reservation_transaction_fill_base     BEFORE INSERT → triggers/fn_reservation_transaction_fill_base.sql
--   trg_reservation_transaction_reverse       BEFORE INSERT WHEN cancelling → triggers/fn_reservation_transaction_reverse.sql
--   trg_reservation_transaction_overpay_debt  BEFORE INSERT → triggers/fn_reservation_transaction_overpay_debt.sql
--   trg_reservation_transaction_debt_join     BEFORE INSERT → triggers/fn_reservation_transaction_debt_join.sql on the cloud,
--                                             triggers/fn_reservation_transaction_debt_join_local.sql on the shop PC (0210):
--                                             a debt on a customer with the app only from the request they confirmed
--                                             (DEBT CONFIRMED FIRST RULE, 0235)
--   trg_reservation_transaction_paid          AFTER INSERT → triggers/fn_reservation_recompute_paid.sql
--   trg_reservation_transaction_customer_debt AFTER INSERT WHEN a debt type → triggers/fn_business_customer_debt.sql
--   trg_reservation_transaction_summary       AFTER INSERT → triggers/fn_business_summary_recompute.sql (B)
--   trg_reservation_transaction_immutable     BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
--   trg_reservation_transaction_debt_customer_active  BEFORE INSERT of a new debt → triggers/fn_reservation_transaction_debt_customer_active.sql
--                                             (only on an active customer (DATABASE IS THE GATE RULE, 0068))
--   trg_reservation_transaction_change_cash  BEFORE INSERT of a new change row → triggers/fn_reservation_transaction_change_cash.sql
--                                             (change only for a cash payment, CHANGE GIVEN BACK RULE, 0096)
--   trg_reservation_transaction_refund_cap   CONSTRAINT TRIGGER AFTER INSERT DEFERRABLE INITIALLY DEFERRED →
--                                             triggers/fn_reservation_transaction_refund_cap.sql (net money on the bill
--                                             stays >= 0, including after debt_payment/payment cancellations or corrections,
--                                             allowing same-amount revalued foreign refund copies when net money was >= 0
--                                             before the rate jump, MONEY BACK, 0253, 0414, 0437)
--   trg_reservation_transaction_debt_confirmation  AFTER INSERT of a new debt, cloud only, also for sync pushes →
--                                             triggers/fn_reservation_transaction_debt_confirmation.sql (DEBT CONFIRMATION RULE, 0066)
-- FUNCTIONS:     rpc/record_payment.sql, rpc/record_debt_payment.sql, rpc/close_bill.sql,
--                rpc/cancel_transaction.sql, rpc/correct_transaction.sql, rpc/write_off_debt.sql,
--                rpc/return_items.sql, rpc/refund_bill.sql, rpc/list_overpaid_bills.sql,
--                rpc/refund_overpayment.sql, rpc/finish_online_payment.sql,
--                rpc/apply_online_payment.sql, rpc/apply_online_debt_payment.sql
-- RULES:
--   CHECK id_debt_request only on a positive debt that is not a cancellation; UNIQUE (id_business, id_debt_request): one
--     confirmed request makes one debt (0235). Why: the customer agreed to one debt; a second close using the same request
--     would put it on their account twice.
--   CHECK exchange_rate a real number (not NaN or ±Infinity). Why: NaN orders above every number, so it passes
--     every "> 0" check. Example: damage of NaN cans made the stock NaN, and then 50,000 cans sold from 10 (0039).
--   Unpaid on reservation =
--     final_total
--     - SUM(amount_in_base_currency) WHERE type IN ('payment','refund','write_off','debt')
--
--   Customer X owes = business_customer.debt (kept by fn_business_customer_debt, DEBT RULE)
--     = SUM(amount_in_base_currency) WHERE type = 'debt'
--     - SUM(amount_in_base_currency) WHERE type IN ('debt_payment', 'debt_write_off')
--     (all WHERE id_business_customer = that customer)
--
--   Cash received =
--     SUM(amount_in_base_currency) WHERE type IN ('payment','refund','debt_payment','overpayment')
--                                    AND payment_method = 'cash'
--     (tips are not in it: they are the staff's money, TIP RULE)
--
--   Examples
--     (A) base IQD, pay $50.25 USD, rate 1310 (MONEY IS A NUMBER RULE: amounts as typed):
--         amount = 50.25 → amount_in_base_currency = ROUND(50.25 × 1310, 3) = 65,827.5 IQD. ✓
--
--     (B) base USD, pay €1000 EUR, rate 1.1 (USD per EUR):
--         amount = 1000 → amount_in_base_currency = ROUND(1000 × 1.1, 3) = 1,100 USD. ✓
--
--   PRIMARY KEY (id_business, id) because restaurant might produce the same id locally and push to the cloud, to avoid any conflict. Same for (reservation, reservation_transaction, invoice, invoice_transaction,
--   add_take_money, expenditure, reservation_order, product_finish,
--   product, booking, join_table, Log)
--   -----
--
--   Rows on a closed bill (CLOSED BILL BALANCE RULE):
--     A payment, refund, write_off or debt row, or the cancellation of one, changes the bill's
--     paid. On a closed bill, a lone row like that leaves the bill unbalanced, so the action fails
--     at the end of the transaction with BILL_CLOSED; the correction functions change both sides
--     in one call (correct_transaction, write_off_debt, return_items, refund_bill).
--     debt_payment, debt_write_off, tip and overpayment rows are allowed on a closed bill: they are not in the bill's paid
--     (unpaid = final_total - SUM(payment, refund, write_off, debt)), so they never unbalance it.
--     A customer takes debt at close_bill and pays it back days later on that bill (DEBT RULE);
--     a customer may leave a tip after paying (TIP RULE).
--     (Replaced: trg_reservation_transaction_block_on_discharged refused every one of those rows
--     on a closed bill, and corrections were "not yet implemented".)
--
--   Trigger — fill base-currency amount (BEFORE INSERT):
--
--     trg_reservation_transaction_fill_base
--       Fires: BEFORE INSERT ON reservation_transaction FOR EACH ROW
--       PERFORM 1 FROM Business WHERE id = NEW.id_business FOR KEY SHARE;   -- BASE CURRENCY LOCK
--       IF NEW.id_corrected_transaction IS NOT NULL
--          AND EXISTS (SELECT 1 FROM reservation_transaction o
--                       WHERE o.id_business = NEW.id_business AND o.id = NEW.id_corrected_transaction
--                         AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount) THEN
--         correct_transaction's copy with the same currency and amount (only the method or the
--         customer changed) keeps the rate and base amount of the row it replaces, so the bill's
--         paid ends exactly where it was, whatever today's rate is (CLOSED BILL BALANCE RULE).
--         No rate lookup and no cap. A copy with the same currency and another amount keeps that
--         row's rate and is converted below with it (CORRECTION RATE RULE, 0271); only a copy in
--         another currency takes today's rate, like any new row (correct_transaction settles any gap).
--         SELECT exchange_rate, amount_in_base_currency
--           INTO NEW.exchange_rate, NEW.amount_in_base_currency
--           FROM reservation_transaction
--          WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction;
--       ELSIF NEW.id_reversed_transaction IS NULL THEN
--         NEW.exchange_rate := fn_current_rate(NEW.id_business, NEW.id_currency);   -- EXCHANGE RATE RULE
--         NEW.amount_in_base_currency :=
--           fn_to_base(NEW.amount, NEW.exchange_rate);   -- MONEY MATH RULE
--
--         Rounding cap for the payment that settles a bill: the same idea as the debt cap below
--         (0417, 0436: never in the base currency, never when raw remaining balance v_raw_left <= 0 or amount < 0.01).
--         IF NEW.type = 'payment' THEN
--           LOCK BEFORE READ: lock the bill before reading what is left on it.
--           SELECT final_total - paid INTO v_raw_left FROM Reservation
--            WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
--           v_left := v_raw_left + COALESCE(app.payment_change_base, 0);
--           IF NEW.exchange_rate <> 1 AND v_raw_left > 0 AND v_left > 0 AND NEW.amount >= 0.01
--              AND NEW.amount_in_base_currency > v_left
--              AND fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
--             NEW.amount_in_base_currency := v_left;
--           END IF;
--         END IF;
--         Why: the bill is in base currency but the customer may pay in another one. If the
--         bill is 65,514 IQD at 1,310, $50.01 is 65,513 (1 IQD left, the bill cannot close)
--         and $50.02 is 65,526 (12 IQD above the total, which close_bill would have to give
--         back, OPEN BILL RULE). When the payment is the smallest amount
--         in its currency that covers what is left, its base value is capped to exactly what
--         is left; the drawer still gets the native $50.02. In the base currency the cap never
--         applies (one unit less never covers less), so only foreign payments are affected.
--
--         Rounding cap for the payment that settles a debt
--         (0417, 0436: never in the base currency, never when raw open debt v_raw_owed <= 0 or amount < 0.01).
--         IF NEW.type = 'debt_payment' THEN
--           LOCK BEFORE READ: lock before reading what is owed. This trigger runs before the
--           debt overpay trigger (which also locks), so without this two debt payments at the
--           same moment would both cap against the old value.
--           What is still owed on this bill (BILL DEBT RULE): lock the bill, then the customer
--           (lock order bill → business_customer), then add up the bill's debt rows.
--           PERFORM 1 FROM Reservation
--            WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
--           PERFORM 1 FROM business_customer
--            WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
--           v_raw_owed := fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer);
--           v_owed := v_raw_owed + COALESCE(app.payment_change_base, 0);
--           IF NEW.exchange_rate <> 1 AND v_raw_owed > 0 AND v_owed > 0 AND NEW.amount >= 0.01
--              AND NEW.amount_in_base_currency > v_owed
--              AND fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
--             NEW.amount_in_base_currency := v_owed;
--           END IF;
--         END IF;
--         Why: the customer owes in base currency but may pay in another one, and
--         one cent of that currency can be worth many base units (CENT STEP RULE)
--         (1 US cent = 13.1 IQD at 1310). If the bill's debt is 65,514 IQD, $50.01 is
--         65,513 (1 IQD left owing forever) and $50.02 is 65,526 (rejected as
--         overpay). When the payment is the smallest amount in its currency that
--         covers the debt (one unit less would not), its base value is capped to
--         exactly what is owed, so the debt reaches 0. The cash in the drawer is
--         still the native amount paid ($50.02). Any larger overpay is still
--         rejected by the debt overpay trigger.
--       END IF;
--       The app never sends amount_in_base_currency; this trigger always sets it.
--       The exact result can have more decimals than the 3 the column keeps ($50.0001 is not
--       allowed, but 1.234 at 1,310.0333 = 1,616.581 IQD), so it must be rounded. Calculating it here means
--       the app and the database can never round differently.
--       Reversal rows are skipped: the reversal trigger sets
--       original.amount_in_base_currency × -1.
--
--   Trigger on insert, when id_reversed_transaction is set:
--
--   look up the original row
--   reject if the original is itself a cancellation row (id_reversed_transaction IS NOT NULL)
--   overwrite type, id_reservation, id_business, id_business_customer, id_currency, exchange_rate, payment_method, is_change, id_payment_transaction and id_staff with the original's values (REVERSAL RULE: the currency, method and staff member always come from the original, never from the app)
--   set amount                 = original.amount × -1
--   set amount_in_base_currency = original.amount_in_base_currency × -1
--
--   CHECK (
--     id_reversed_transaction IS NOT NULL
--     OR (type = 'refund' AND amount < 0)
--     OR (type = 'debt_payment' AND is_change AND amount < 0)
--     OR (type IN ('debt', 'write_off', 'debt_write_off', 'overpayment') AND amount <> 0)
--     OR (type NOT IN ('refund', 'debt', 'write_off', 'debt_write_off', 'overpayment') AND NOT is_change AND amount > 0)
--   )
--     A debt payment's change (0258) is a negative 'debt_payment' row: it adds back to what is owed what was handed
--     back, so the debt goes down by what stays. Example: $20 (26,200) for 15,000, 11,200 IQD back: −26,200 + 11,200.
--     A 'debt' row is positive when a customer takes a debt (close_bill) and negative when a
--     returned item or a refund takes value off that debt (MONEY BACK, at CORRECTIONS).
--     A 'write_off' or 'debt_write_off' row is positive when something is forgiven and
--     negative only when MONEY BACK takes that forgiveness back (steps 2 and 3), so a
--     forgiven amount is never paid out as money.
--
--   CHECK (
--     (amount >= 0 AND amount_in_base_currency >= 0)
--     OR
--     (amount <  0 AND amount_in_base_currency <= 0)
--   )
--     amount and amount_in_base_currency must carry the same sign.
--     Normal payment/refund flows set both consistently; reversal rows
--     copy both signs from the original × -1. If a future migration sets
--     amount = -X but leaves amount_in_base_currency = +Y, this CHECK
--     rejects the row instead of silently corrupting every balance.
--
--   CHECK (
--     type NOT IN ('debt', 'debt_payment', 'debt_write_off')
--     OR id_business_customer IS NOT NULL
--   )   -- debt always needs to know who owes it
--
--   CHECK ((type IN ('write_off', 'debt', 'debt_write_off')) = (payment_method IS NULL))
--     only rows that move money carry a method (PAYMENT METHOD RULE).
--
--   CHECK (is_change = false OR (type IN ('refund', 'debt_payment') AND payment_method = 'cash'))
--     change is cash handed back, so it is always a cash row: a refund with a bill payment, a debt payment with a debt
--     payment (0258), never a payment counted on the bill (CHANGE GIVEN BACK RULE).
--
--   CHECK (is_change = (id_payment_transaction IS NOT NULL))
--     every change row points to its payment, and only change rows do (CHANGE GIVEN BACK RULE).
--   a new change row's payment is a cash payment (trg_reservation_transaction_change_cash, 0096; a CHECK cannot read
--     another row); a debt payment's change is a 'debt_payment' row of its customer and bill (0258). Why: change is cash out of the drawer; "$100 by card, 116,000 IQD change" took cash for a card
--     never swiped.
--   FOREIGN KEY (id_business, id_payment_transaction) REFERENCES reservation_transaction(id_business, id)
--     per business, same reason as id_reversed_transaction below.
--     record_payment and correct_transaction also check that the row it points to is a 'payment'
--     of the same bill (REQUEST VALIDATION RULE).
--
--   UNIQUE (id_business, id_reversed_transaction)   -- a row can be cancelled only once
--   FOREIGN KEY (id_business, id_reversed_transaction) REFERENCES reservation_transaction(id_business, id)
--     per business: every local server starts ids at 1, so a global UNIQUE would
--     reject business B reversing its row 5 after business A reversed its row 5
--     on the cloud, and B's sync would stop.
--
--   UPDATE and DELETE are blocked by trg_reservation_transaction_immutable → fn_raise_immutable.
--   Corrections are new rows with id_reversed_transaction set.

CREATE TABLE public.reservation_transaction (
  id                       bigserial      NOT NULL,
  id_business              bigint         NOT NULL,
  id_reservation           bigint         NOT NULL,
  id_currency              bigint         NOT NULL,
  exchange_rate            numeric(30,15) NOT NULL,
  type                     public.reservation_transaction_type NOT NULL,
  payment_method           public.payment_method NULL,
  is_change                boolean        NOT NULL DEFAULT false,
  id_payment_transaction   bigint         NULL,
  amount                   numeric(19,3)         NOT NULL,
  amount_in_base_currency  numeric(19,3)         NOT NULL,
  id_business_customer     bigint         NULL,
  id_staff                 bigint         NULL,
  id_reversed_transaction  bigint         NULL,
  id_corrected_transaction bigint         NULL,
  id_debt_request          bigint         NULL,   -- 0235: the request the customer confirmed (DEBT CONFIRMED FIRST RULE)
  note                     text           NULL,
  created_at               timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_transaction_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_transaction_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT reservation_transaction_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_customer_fkey FOREIGN KEY (id_business, id_business_customer)
    REFERENCES public.business_customer (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_payment_fkey FOREIGN KEY (id_business, id_payment_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_corrected_fkey FOREIGN KEY (id_business, id_corrected_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_transaction_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT reservation_transaction_amount_sign_check CHECK (
    id_reversed_transaction IS NOT NULL
    OR (type = 'refund' AND amount < 0)
    OR (type = 'debt_payment' AND is_change AND amount < 0)
    OR (type IN ('debt', 'write_off', 'debt_write_off', 'overpayment') AND amount <> 0)
    OR (type NOT IN ('refund', 'debt', 'write_off', 'debt_write_off', 'overpayment') AND NOT is_change AND amount > 0)),
  CONSTRAINT reservation_transaction_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency <= 0)),
  CONSTRAINT reservation_transaction_customer_check CHECK (
    (type IN ('debt', 'debt_payment', 'debt_write_off')) = (id_business_customer IS NOT NULL)),
  CONSTRAINT reservation_transaction_method_check CHECK (
    (type IN ('write_off', 'debt', 'debt_write_off')) = (payment_method IS NULL)),
  CONSTRAINT reservation_transaction_change_cash_check CHECK (
    NOT is_change OR (type IN ('refund', 'debt_payment') AND payment_method = 'cash')),
  CONSTRAINT reservation_transaction_change_link_check CHECK (is_change = (id_payment_transaction IS NOT NULL)),
  -- DATABASE IS THE GATE RULE (0068): a write-off, a forgiven debt and a correction always say why (NOTE_REQUIRED)
  CONSTRAINT reservation_transaction_note_check CHECK (
    (id_reversed_transaction IS NOT NULL OR type NOT IN ('write_off', 'debt_write_off') OR pg_catalog.btrim(COALESCE(note, '')) <> '')
    AND (id_corrected_transaction IS NULL OR pg_catalog.btrim(COALESCE(note, '')) <> '')),
  -- *_finite: a real number. NaN orders above every number, so it passes every "> 0" check (REQUEST VALIDATION RULE)
  CONSTRAINT reservation_transaction_exchange_rate_finite CHECK (exchange_rate <> 'NaN'::numeric AND exchange_rate <> 'Infinity'::numeric AND exchange_rate <> '-Infinity'::numeric),
  CONSTRAINT reservation_transaction_debt_request_check CHECK (
    id_debt_request IS NULL OR (type = 'debt' AND amount > 0 AND id_reversed_transaction IS NULL))
);
CREATE UNIQUE INDEX reservation_transaction_debt_request_key ON public.reservation_transaction (id_business, id_debt_request)
  WHERE id_debt_request IS NOT NULL;

CREATE INDEX reservation_transaction_bill_idx ON public.reservation_transaction (id_business, id_reservation);
CREATE INDEX reservation_transaction_customer_idx ON public.reservation_transaction (id_business, id_business_customer);
CREATE INDEX reservation_transaction_created_idx ON public.reservation_transaction (id_business, created_at);
