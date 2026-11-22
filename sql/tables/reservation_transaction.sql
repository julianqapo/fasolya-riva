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
-- -note
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Every money event on a bill: payments, refunds, change given back, write-offs,
--                debts, debt payments, forgiven debts, tips. Append-only: a mistake is undone by a
--                cancellation row and corrected by a copy (REVERSAL RULE, CORRECTIONS).
-- USED BY:       payment screens (record_payment, record_debt_payment, close_bill: 'take_payment';
--                cancel_transaction: 'cancel_payment'; the corrections: 'corrections'); drawer,
--                debt and sales reports.
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_transaction(id_business, id_reservation)
--   currency, business_customer, staff (id_business, id_x)
--   reservation_transaction(id_business, id) → itself (id_payment_transaction for change,
--     id_reversed_transaction one-to-one, id_corrected_transaction)
-- FIELDS:
--   id                        (bigint) row number
--   id_business               (bigint) the business
--   id_reservation            (bigint) the bill (a debt payment points to the bill it pays)
--   id_currency               (bigint) the money's currency; a cancellation copies the original's
--   exchange_rate             (numeric(30,15)) from fn_current_rate, never the app
--   type                      (reservation_transaction_type: payment | refund | write_off | debt |
--                             debt_payment | debt_write_off | tip)
--   payment_method            (payment_method) required where money moves; NULL for write_off,
--                             debt, debt_write_off
--   is_change                 (boolean) a cash refund handed back with a payment in another currency
--   id_payment_transaction    (bigint) the payment a change row belongs to
--   amount                    (bigint) in id_currency, never 0; sign by type (CHECK)
--   amount_in_base_currency   (bigint) set by the fill_base trigger, never by the app
--   id_business_customer      (bigint) who owes: required for debt, debt_payment, debt_write_off only
--   id_staff                  (bigint) who received or recorded the money
--   id_reversed_transaction   (bigint) the row this one cancels
--   id_corrected_transaction  (bigint) the cancelled row this one replaces (correct_transaction)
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
--   trg_reservation_transaction_debt_join     BEFORE INSERT, cloud only → triggers/fn_reservation_transaction_debt_join.sql
--   trg_reservation_transaction_paid          AFTER INSERT → triggers/fn_reservation_recompute_paid.sql
--   trg_reservation_transaction_customer_debt AFTER INSERT WHEN a debt type → triggers/fn_business_customer_debt.sql
--   trg_reservation_transaction_summary       AFTER INSERT → triggers/fn_business_summary_recompute.sql (B)
--   trg_reservation_transaction_immutable     BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     rpc/record_payment.sql, rpc/record_debt_payment.sql, rpc/close_bill.sql,
--                rpc/cancel_transaction.sql, rpc/correct_transaction.sql, rpc/write_off_debt.sql,
--                rpc/return_items.sql, rpc/refund_bill.sql
-- RULES:
--   The 7 CHECKs of the design notes (amount sign by type, same sign as base, a customer on debt
--     types, a method exactly where money moves, change is a cash refund, change ⇔ its payment link).
--   UNIQUE (id_business, id_reversed_transaction): a row is cancelled once.
--   Append-only. Never hard-deleted.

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
  amount                   bigint         NOT NULL,
  amount_in_base_currency  bigint         NOT NULL,
  id_business_customer     bigint         NULL,
  id_staff                 bigint         NULL,
  id_reversed_transaction  bigint         NULL,
  id_corrected_transaction bigint         NULL,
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
    OR (type IN ('debt', 'write_off', 'debt_write_off') AND amount <> 0)
    OR (type NOT IN ('refund', 'debt', 'write_off', 'debt_write_off') AND amount > 0)),
  CONSTRAINT reservation_transaction_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT reservation_transaction_customer_check CHECK (
    (type IN ('debt', 'debt_payment', 'debt_write_off')) = (id_business_customer IS NOT NULL)),
  CONSTRAINT reservation_transaction_method_check CHECK (
    (type IN ('write_off', 'debt', 'debt_write_off')) = (payment_method IS NULL)),
  CONSTRAINT reservation_transaction_change_cash_check CHECK (
    NOT is_change OR (type = 'refund' AND payment_method = 'cash')),
  CONSTRAINT reservation_transaction_change_link_check CHECK (is_change = (id_payment_transaction IS NOT NULL))
);

CREATE INDEX reservation_transaction_bill_idx ON public.reservation_transaction (id_business, id_reservation);
CREATE INDEX reservation_transaction_customer_idx ON public.reservation_transaction (id_business, id_business_customer);
CREATE INDEX reservation_transaction_created_idx ON public.reservation_transaction (id_business, created_at);
