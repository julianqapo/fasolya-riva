-- debt_confirmation:
-- -id
-- -id_business
-- -id_reservation_transaction
-- -id_customer
-- -status
-- -created_at
-- -answered_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       DEBT CONFIRMATION RULE: one row per debt put on a customer's app account. The customer's app shows
--                "Riva's restaurant says you owe 50,000 IQD for the bill of 23 Nov. Confirm or deny"; the answer is saved
--                here. A debt counts against a customer only once they confirmed it. The answer is never a field on the
--                debt row: that row belongs to the business and, in hybrid mode, is written by the shop's PC, which could
--                fake it; this table is written only by the cloud (its trigger) and the customer (answer_debt).
-- USED BY:       trg_reservation_transaction_debt_confirmation (adds the pending row), rpc/answer_debt.sql (the customer's
--                answer), rpc/list_my_debts.sql (the customer's "My debts"), the staff app's customer and debt screens
--                (read through RLS: which debts are confirmed, denied or not answered).
-- RELATIONSHIPS: reservation_transaction(id_business, id) → debt_confirmation(id_business, id_reservation_transaction)
--                (one-to-one: UNIQUE). customer.id → debt_confirmation.id_customer (plain uuid, no foreign key, like
--                join_table: CUSTOMER ID RULE).
-- FIELDS:
--   id                          (bigint) row number (cloud)
--   id_business                 (bigint) the business that put the debt on the account
--   id_reservation_transaction  (bigint) the positive 'debt' row (reservation_transaction) the customer is asked about
--   id_customer                 (uuid) the app account the debt was put on (business_customer.id_customer at that time)
--   status                      (varchar(10)) 'pending' (not answered yet), 'confirmed', 'denied'
--   created_at                  (timestamptz) when the debt reached the cloud and the question was made
--   answered_at                 (timestamptz) when the customer answered; NULL while pending
-- TRIGGERS:      trg_debt_confirmation_answer_final  BEFORE UPDATE → triggers/fn_answer_final.sql: an answer is final
--                (DATABASE IS THE GATE RULE, 0069). The rows are made by trg_reservation_transaction_debt_confirmation
--                (AFTER INSERT ON reservation_transaction, cloud only) → triggers/fn_reservation_transaction_debt_confirmation.sql
--                trg_debt_confirmation_push_ask AFTER INSERT and trg_debt_confirmation_push_denied AFTER UPDATE OF status (to
--                denied) → triggers/fn_debt_confirmation_push.sql: queue the question for the customer and the denial for
--                the owner and staff who handle debts (PUSH RULE, 0150)
-- FUNCTIONS:     triggers/fn_reservation_transaction_debt_confirmation.sql (insert), rpc/answer_debt.sql (update),
--                rpc/list_my_debts.sql (read), rpc/push_batch.sql (read, for the notification)
-- RULES:
--   UNIQUE (id_business, id_reservation_transaction): one question per debt row. Why: a sync retry of the same debt row
--     must not ask twice.
--   CHECK status in the three values; CHECK pending exactly when answered_at is NULL. An answer is final: a confirmed
--     debt cannot be denied later, nor the reverse (DEBT_ALREADY_ANSWERED). Why: the business must be able to rely on
--     a confirmation, and the customer on a denial.
--   Never deleted (SOFT-DELETE RULE): it is the record of what the customer agreed to. A deleted account's pending row
--     stays pending (nobody can answer it any more), which the owner sees.
--   Changes nothing in the business's books: a denied debt stays a debt there, marked disputed on the owner's screen,
--     until the owner corrects it with the existing tools (the bill is closed and must stay balanced, CLOSED BILL
--     BALANCE RULE).
--   RLS: the customer reads their own rows, those made since their account started (ONE LOGIN TWO APPS RULE point 4, 0082); staff with take_payment, manage_customers or corrections read their
--     business's rows (DEBT CUSTOMER READ RULE); the business's active local server reads them. No login writes it.

CREATE TABLE public.debt_confirmation (
  id                          bigserial   NOT NULL,
  id_business                 bigint      NOT NULL,
  id_reservation_transaction  bigint      NOT NULL,
  id_customer                 uuid        NOT NULL,
  status                      varchar(10) NOT NULL DEFAULT 'pending',
  created_at                  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  answered_at                 timestamptz NULL,
  CONSTRAINT debt_confirmation_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT debt_confirmation_debt_key UNIQUE (id_business, id_reservation_transaction),
  CONSTRAINT debt_confirmation_debt_fkey FOREIGN KEY (id_business, id_reservation_transaction)
    REFERENCES public.reservation_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT debt_confirmation_status_check CHECK (status IN ('pending', 'confirmed', 'denied')),
  CONSTRAINT debt_confirmation_answered_check CHECK ((status = 'pending') = (answered_at IS NULL))
);

CREATE INDEX debt_confirmation_customer_idx ON public.debt_confirmation (id_customer, created_at);
