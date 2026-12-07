-- debt_request:
-- -id
-- -id_business
-- -id_join_table
-- -id_staff
-- -amount
-- -status
-- -name
-- -phone_number
-- -created_at
-- -confirmed_at
-- -ended_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       DEBT CONFIRMED FIRST RULE (0235): a debt on a customer who has the app is asked before it exists. Staff
--                pick someone who joined the table (by the nickname the other guests see, never a phone or an email) and
--                an amount; the customer's app asks "Riva asks you to confirm a debt of 10,000 IQD"; the customer confirms
--                and chooses the phone the business may call, or denies. Only a confirmed request can become the bill's
--                debt (close_bill), so the bill stays open until the customer agreed, and the database never counts a debt
--                nobody agreed to. Staff see the customer's name and phone only once they confirmed. Why a table of its
--                own and not a field on the debt row: the debt row is the business's and, in hybrid mode, the shop PC's,
--                which could fake an answer; this table is written only by the cloud's functions.
-- USED BY:       the staff app's Close bill window (list_bill_debts, ask_debt, remove_debt_request and their _server
--                versions for a hybrid shop PC), close_bill (through fn_debt_request_read), the customer app's bell
--                (list_my_debt_requests, answer_debt_request), the shop PC (read_bill_debts)
-- RELATIONSHIPS: join_table(id_business, id) → debt_request(id_business, id_join_table) (one-to-many: a join may be
--                asked again after a removal or a denial; only one open at a time). The bill and the customer are the
--                join's (join_table.id_reservation, join_table.id_customer), never copied, so they can never disagree.
--                staff(id_business, id) → debt_request(id_business, id_staff) (one-to-many: who asked).
--                debt_request(id_business, id) → reservation_transaction(id_business, id_debt_request) (one-to-one: the
--                debt made from it; no foreign key, the debt row is on both servers and this table on the cloud only).
-- FIELDS:
--   id            (bigint) row number (cloud)
--   id_business   (bigint) the business that asks
--   id_join_table (bigint) the customer's seat at the bill: which bill, which app customer
--   id_staff      (bigint) who asked
--   amount        (numeric(19,3)) the debt asked, in the business's base currency (close_bill puts a debt in the base currency)
--   status        (varchar(10)) 'pending' (asked, not answered), 'confirmed', 'denied', 'removed' (staff took it back),
--                 'closed' (the bill closed without it, or the customer deleted the account), 'used' (it is the bill's debt)
--   name          (varchar(200)) the customer's name, copied when they confirm (the name the business customer gets); NULL
--                 otherwise
--   phone_number  (varchar(30)) the phone the customer chose to share, copied when they confirm; NULL otherwise
--   created_at    (timestamptz) when staff asked
--   confirmed_at  (timestamptz) when the customer confirmed; NULL if they never did
--   ended_at      (timestamptz) when it was denied, removed, closed or used; NULL while it is open
-- TRIGGERS:      trg_debt_request_guard BEFORE INSERT OR UPDATE → triggers/fn_debt_request_guard.sql: a new request is
--                pending, on a seat still at an open bill; a request only moves forward (pending → confirmed / denied /
--                removed / closed, confirmed → used / removed / closed, removed or closed after a confirmation → used,
--                denied → removed); what was asked never changes (DATABASE IS THE GATE RULE)
--                trg_debt_request_push AFTER INSERT → triggers/fn_debt_request_push.sql: queues "confirm or deny" for the
--                customer (PUSH RULE)
-- FUNCTIONS:     rpc/fn_ask_debt.sql (insert, through ask_debt / ask_debt_server), rpc/fn_remove_debt_request.sql (update,
--                through remove_debt_request / remove_debt_request_server), rpc/answer_debt_request.sql (update),
--                rpc/fn_bill_debts.sql (read, through list_bill_debts / list_bill_debts_server), rpc/read_bill_debts.sql,
--                rpc/fn_debt_request_read.sql (read and lock, for close_bill and the debt guard), rpc/list_my_debt_requests.sql,
--                rpc/fn_discharge_join_tables.sql (used / closed when the bill closes), rpc/delete_customer_account.sql
--                (closed, name and phone erased), rpc/push_batch.sql (read, for the notification)
-- RULES:
--   PRIMARY KEY (id_business, id); FOREIGN KEY (id_business, id_join_table) → join_table, (id_business, id_staff) →
--     staff (BUSINESS ISOLATION RULE).
--   CHECK amount > 0. CHECK status in the six values, and each status with its times: pending has neither, confirmed
--     has confirmed_at and the name and phone, used has both times, denied / removed / closed have ended_at. Why: a
--     confirmed request without a phone would let staff put a debt on someone they cannot call.
--   UNIQUE (id_business, id_join_table) WHERE status IN ('pending', 'confirmed'): one open request per seat. Why: a
--     second request for the same guest would be two debts the customer could confirm for one bill; staff change an
--     amount by removing the request and asking again.
--   A confirmed request's name and phone are erased when it ends without being used (removed, closed) and when the
--     customer deletes the account. Why: the phone was shared for this one debt only.
--   Never deleted (SOFT-DELETE RULE): it is the record of what was asked and what the customer answered.
--   RLS on, no policy: logins read it only through the functions above (staff never see a phone before it is
--     confirmed; RPC ONLY RULE). No login writes it.

CREATE TABLE public.debt_request (
  id            bigserial    NOT NULL,
  id_business   bigint       NOT NULL,
  id_join_table bigint       NOT NULL,
  id_staff      bigint       NOT NULL,
  amount        numeric(19,3)       NOT NULL,
  status        varchar(10)  NOT NULL DEFAULT 'pending',
  name          varchar(200) NULL,
  phone_number  varchar(30)  NULL,
  created_at    timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  confirmed_at  timestamptz  NULL,
  ended_at      timestamptz  NULL,
  CONSTRAINT debt_request_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT debt_request_join_fkey FOREIGN KEY (id_business, id_join_table)
    REFERENCES public.join_table (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT debt_request_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT debt_request_amount_check CHECK (amount > 0),
  CONSTRAINT debt_request_status_check CHECK (
       (status = 'pending' AND confirmed_at IS NULL AND ended_at IS NULL)
    OR (status = 'confirmed' AND confirmed_at IS NOT NULL AND ended_at IS NULL AND name IS NOT NULL AND phone_number IS NOT NULL)
    OR (status = 'used' AND confirmed_at IS NOT NULL AND ended_at IS NOT NULL)
    OR (status IN ('denied', 'removed', 'closed') AND ended_at IS NOT NULL))
);
CREATE UNIQUE INDEX debt_request_one_open ON public.debt_request (id_business, id_join_table) WHERE status IN ('pending', 'confirmed');
ALTER TABLE public.debt_request ENABLE ROW LEVEL SECURITY;
