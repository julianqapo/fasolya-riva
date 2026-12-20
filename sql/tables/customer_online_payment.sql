-- customer_online_payment:
-- -id
-- -id_business
-- -id_reservation
-- -id_customer
-- -id_business_payment_gateway
-- -amount
-- -id_currency
-- -status
-- -provider_ref
-- -failure_reason
-- -id_reservation_transaction
-- -created_at
-- -paid_at
-- -updated_at
-- -request_key
-- -taken_at
-- -id_business_customer
-- -asked_at
-- -gateway_settings
-- -gateway_secret_id
-- -gateway_is_test_mode
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One row each time a customer tries to pay a bill, or their own debt (id_business_customer set, 0319), online, with the business's own provider account
--                (ONLINE PAYMENT GATEWAY RULE, owner 2026-12-13). The cloud is its source of truth in both modes: the
--                provider confirms the payment to the cloud, which always has internet. A cloud business's bill gets its
--                payment row at once; a hybrid business's shop PC takes each confirmed payment from the cloud and puts it
--                on its own bill (list_online_payments, apply_online_payment, mark_online_payments_taken, 0300, 0301). The
--                customer sees their own payments in the
--                app (the table's Bill tab, and History).
--                Why cloud only: if the payment were kept on the shop PC, a failure there could go unnoticed; on the cloud
--                nothing is lost while the shop is offline. Example: Riva's internet drops while Sara pays 25,000 IQD with
--                ZainCash; the payment waits on the cloud, Sara's phone shows "Paid online", and the shop PC puts it on
--                table 4's bill when the internet is back.
--                A try is started by the customer (start_online_payment), given the provider's id and finished by the
--                payment-gateway cloud function, which asks the provider itself (0296); a hybrid business's shop PC lists the
--                paid ones it has not taken (list_online_payments), puts each on its own bill (apply_online_payment) and marks
--                it taken (mark_online_payments_taken, 0300). One paid after its bill was closed is on no bill: Corrections
--                lists it under "Paid online, not on a bill" until staff give it back (status 'refunded', 0303).
--                A debt is paid online from the customer app's Debts (start_debt_payment, owner 2026-12-13, point 12): the paid
--                try goes on that debt as a debt payment (fn_take_online_debt_payment: finish_online_payment on a cloud
--                business, apply_online_debt_payment on the shop PC), or, when less is still owed than it paid (the cashier
--                took cash for it meanwhile), on no row, and Corrections lists it the same way.
-- USED BY:       start_online_payment, start_debt_payment (insert), set_online_payment_ref, finish_online_payment, mark_online_payments_taken,
--                approve_local_server (update: a taken mark whose row never arrived is emptied, 0375),
--                fn_give_back_online_payment (update), my_online_payment, get_my_bill, list_online_payments,
--                list_waiting_online_payments (read; update: asked_at, 0360), release_waiting_online_payments (update: asked_at,
--                0369), fn_late_online_payments (read).
-- RELATIONSHIPS: business.id → customer_online_payment.id_business   (one-to-many)
--                reservation (id_business, id) → customer_online_payment (id_business, id_reservation)   (one-to-many: a bill
--                  may be paid in parts, and a failed try is followed by another)
--                customer.id → customer_online_payment.id_customer   (one-to-many)
--                business_customer (id_business, id) → customer_online_payment (id_business, id_business_customer)   (one-to-many,
--                  only on a debt's payment: the business's customer whose debt it pays, 0319)
--                business_payment_gateway (id_business, id) → customer_online_payment (id_business, id_business_payment_gateway)
--                currency (id_business, id) → customer_online_payment (id_business, id_currency)
--                reservation_transaction (id_business, id) → customer_online_payment (id_business, id_reservation_transaction)
--                  (one-to-one, no foreign key: in hybrid mode the payment row is made on the shop PC and reaches the cloud
--                  later through sync, so the cloud may not have it yet)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                            (bigint) the row
--   id_business                   (bigint) the business being paid
--   id_reservation                (bigint) the bill: the one paid, or the one the paid debt is on
--   id_customer                   (uuid) the customer who pays
--   id_business_payment_gateway   (bigint) the business's provider account used
--   amount                        (numeric 19,3) what is paid, worked out by the database from the bill, never sent by the
--                                 phone (MINIMUM INPUT RULE)
--   id_currency                   (bigint) its currency (ZainCash: the business's IQD)
--   status                        (varchar 20) 'pending' (sent to the provider), 'paid', 'failed', 'cancelled' (the
--                                 customer left the provider's page), 'refunded' (it was paid after its bill was closed,
--                                 so it is on no bill, and staff gave the money back: give_back_online_payment, 0303)
--   provider_ref                  (varchar 100) the provider's own id of the payment, once it gave one
--   failure_reason                (varchar 500) the provider's reason, for a failed payment
--   id_reservation_transaction    (bigint) the payment row it put on the bill, once paid and put there
--   created_at                    (timestamptz) when the customer started paying
--   paid_at                       (timestamptz) when the provider confirmed it
--   updated_at                    (timestamptz) last changed
--   request_key                   (uuid) the customer's tap (REQUEST KEY RULE): a "Try again" gives back the same try (0296)
--   taken_at                      (timestamptz) when a hybrid business's shop PC took the paid payment (0300): put on its bill
--                                 (id_reservation_transaction then names the row it made there), or its bill was already
--                                 closed or not there (id_reservation_transaction stays empty; Corrections lists it, 0303). Empty
--                                 on a cloud business: the cloud puts the payment on the bill itself. Why: without it, a
--                                 payment whose bill had closed would be listed to the shop PC every 20 seconds forever.
--                                 Emptied again, with id_reservation_transaction, by approve_local_server when the owner
--                                 approves another PC and the row the PC before named never reached the cloud (0375), so the
--                                 new PC takes the payment again. Why: the row died with the old PC, and the payment was
--                                 in no list.
--   id_business_customer          (bigint) empty: the try pays the bill. Set (0319): it pays this business customer's debt on
--                                 the bill (the debt the customer confirmed, start_debt_payment), and paid it becomes a debt
--                                 payment on it, never a payment on the bill. Why its own column: a debt is a business
--                                 customer's on one bill (fn_bill_open_debt), and the shop PC needs both to find it.
--   asked_at                      (timestamptz) when the payment sweep last asked the provider about it (0360): set by
--                                 list_waiting_online_payments as it lists the try, empty while never asked. The sweep asks
--                                 the ones never asked first, then the ones asked longest ago (fn_online_payment_due). Why:
--                                 with the 100 newest asked each time, an older paid try was never asked on a busy night.
--                                 Emptied again by release_waiting_online_payments for a try the run listed but never
--                                 reached before its 25 seconds ran out (0369), so the next run asks it first.
--   gateway_settings              (jsonb) 0370: the account the try is paid into, as it was when the try was saved: a copy of
--   gateway_secret_id             (uuid)  business_payment_gateway.settings, secret_id (its Vault secret) and is_test_mode,
--   gateway_is_test_mode          (boolean) made by trg_online_payment_account and never changed. The payment is started,
--                                 and asked about by the customer's way back and the payment sweep, with this account only
--                                 (cloud/functions/payment-gateway/account.ts: readTryAccount), whatever the owner saves later.
--                                 Why: saving another account replaced the business's one row, and a try paid into the old
--                                 account was looked for in the new one. Example: Sara pays 30,000 at 20:25 into FastPay store
--                                 "riva-old"; at 21:40 Riva saves "riva-new"; her try is still asked at riva-old. Tries saved
--                                 before 0370 were given their account's row as it was then.
-- TRIGGERS:      trg_online_payment_account BEFORE INSERT OR UPDATE OF gateway_settings, gateway_secret_id, gateway_is_test_mode →
--                triggers/fn_online_payment_account.sql: copies the account the try is paid into on insert, and refuses any
--                change of that copy (INVALID_VALUE; point 2, 0370)
--                trg_online_payment_not_during_move BEFORE INSERT → triggers/fn_online_payment_not_during_move.sql: no new try
--                while the business moves between the cloud and its shop PC (PAYMENTS_PAUSED; ONLINE PAYMENT GATEWAY RULE point 11, 0307)
--                trg_online_payment_ref_in_time BEFORE INSERT OR UPDATE OF provider_ref → triggers/fn_online_payment_ref_in_time.sql:
--                the provider's id (its page) only while the try holds its bill, a minute without an id, and for a bill's try
--                only while the bill's money still covers it, counted under the bill's lock (PAYMENT_TRY_FAILED; point 7, 0317,
--                0361)
-- FUNCTIONS:     rpc/start_online_payment.sql, rpc/start_debt_payment.sql, rpc/fn_take_online_debt_payment.sql (a debt's, 0318, 0319), rpc/set_online_payment_ref.sql, rpc/finish_online_payment.sql,
--                rpc/my_online_payment.sql, rpc/get_my_bill.sql, rpc/list_online_payments.sql, rpc/mark_online_payments_taken.sql,
--                rpc/list_waiting_online_payments.sql, rpc/release_waiting_online_payments.sql, rpc/wake_payment_sweep.sql and rpc/fn_online_payment_due.sql (the payment
--                sweep, 0302, 0360),
--                rpc/fn_late_online_payments.sql, rpc/list_late_online_payments.sql, rpc/list_late_online_payments_server.sql,
--                rpc/fn_give_back_online_payment.sql, rpc/give_back_online_payment.sql and
--                rpc/give_back_online_payment_server.sql (Given back, 0303),
--                rpc/approve_local_server.sql (a new shop PC takes again what the old one never sent, 0375),
--                rpc/fn_online_payments_waiting.sql (what a move waits for, 0307), rpc/fn_online_payment_holds.sql (how long a
--                waiting try holds its bill: 15 minutes with the provider's page, 1 minute without, 0317)
-- RULES:
--   PRIMARY KEY (id_business, id), UNIQUE (id) (BUSINESS ISOLATION RULE).
--   UNIQUE (id_customer, request_key): one try per tap (0296).
--   UNIQUE (id_business_payment_gateway, provider_ref): the provider's id is one payment, so a confirmation that arrives
--     twice (the customer's return to the app and the payment sweep) is saved once.
--   CHECK amount > 0.
--   CHECK status IN ('pending', 'paid', 'failed', 'cancelled', 'refunded').
--   CHECK paid_at is set exactly when the status is 'paid' or 'refunded'.
--   CHECK failure_reason only on a failed payment.
--   CHECK id_reservation_transaction only on a payment that was confirmed.
--   CHECK a confirmed payment has its provider_ref.
--   CHECK taken_at only on a payment that was confirmed (0300): the shop PC takes only paid payments.
--   FOREIGN KEY (id_business, id_business_customer) → business_customer (0319, NOT VALID: no row had it before): a debt's
--     payment names a customer of the same business.
--   CHECK a payment given back ('refunded') is on no bill (0303, NOT VALID: no row was refunded before): only money that
--     reached no bill is given back this way; one on a bill is given back from the bill (Corrections, Money back). Why: a
--     payment both on the bill and given back would count twice. Example: Sara's 18,000 on table 4's bill is marked
--     given back; the bill still says paid, and the drawer loses 18,000 the day's sales never see.
--   Never deleted: a failed or abandoned try keeps its row, as the customer's and the business's record.
--   INDEX customer_online_payment_waiting_idx (created_at) WHERE status = 'pending' (0302): the payment sweep's every-minute
--     look at the tries still waiting stays quick however many payments the cloud keeps.
--   CHECK the account it is paid into is copied (gateway_settings, gateway_secret_id, gateway_is_test_mode all set; 0370,
--     NOT VALID: the rows before it were given theirs in the same migration).
--   No login reads or writes the table: RLS on, no policy, no grant; the customer reads their own through get_my_bill.
--     Why it matters here too: the account's settings (a store or terminal, never its secret) stay with the business.

CREATE TABLE public.customer_online_payment (
  id                           bigserial      NOT NULL,
  id_business                  bigint         NOT NULL,
  id_reservation               bigint         NOT NULL,
  id_customer                  uuid           NOT NULL,
  id_business_payment_gateway  bigint         NOT NULL,
  amount                       numeric(19,3)  NOT NULL,
  id_currency                  bigint         NOT NULL,
  status                       varchar(20)    NOT NULL DEFAULT 'pending',
  provider_ref                 varchar(100)   NULL,
  failure_reason               varchar(500)   NULL,
  id_reservation_transaction   bigint         NULL,
  created_at                   timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  paid_at                      timestamptz    NULL,
  updated_at                   timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  request_key                  uuid           NULL,
  taken_at                     timestamptz    NULL,   -- 0300: the hybrid shop PC took it
  id_business_customer         bigint         NULL,   -- 0319: the debt it pays (empty: it pays the bill)
  asked_at                     timestamptz    NULL,   -- 0360: when the payment sweep last asked the provider
  gateway_settings             jsonb          NULL,   -- 0370: the account it is paid into, copied when it was saved
  gateway_secret_id            uuid           NULL,   -- 0370: that account's Vault secret
  gateway_is_test_mode         boolean        NULL,   -- 0370: that account's test or live server
  CONSTRAINT customer_online_payment_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_online_payment_id_key UNIQUE (id),
  CONSTRAINT customer_online_payment_ref_key UNIQUE (id_business_payment_gateway, provider_ref),
  CONSTRAINT customer_online_payment_request_key UNIQUE (id_customer, request_key),
  CONSTRAINT customer_online_payment_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_reservation_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_customer_fkey FOREIGN KEY (id_customer) REFERENCES public.customer (id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_gateway_fkey FOREIGN KEY (id_business, id_business_payment_gateway)
    REFERENCES public.business_payment_gateway (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_online_payment_amount_check CHECK (amount > 0),
  CONSTRAINT customer_online_payment_status_check CHECK (status IN ('pending', 'paid', 'failed', 'cancelled', 'refunded')),
  CONSTRAINT customer_online_payment_paid_check CHECK ((paid_at IS NOT NULL) = (status IN ('paid', 'refunded'))),
  CONSTRAINT customer_online_payment_failure_check CHECK (failure_reason IS NULL OR status = 'failed'),
  CONSTRAINT customer_online_payment_transaction_check CHECK (id_reservation_transaction IS NULL OR status IN ('paid', 'refunded')),
  CONSTRAINT customer_online_payment_ref_check CHECK (status NOT IN ('paid', 'refunded') OR provider_ref IS NOT NULL),
  CONSTRAINT customer_online_payment_taken_check CHECK (taken_at IS NULL OR status IN ('paid', 'refunded')),
  CONSTRAINT customer_online_payment_given_back_check CHECK (status <> 'refunded' OR id_reservation_transaction IS NULL) NOT VALID,
  CONSTRAINT customer_online_payment_business_customer_fkey FOREIGN KEY (id_business, id_business_customer)
    REFERENCES public.business_customer (id_business, id) ON DELETE RESTRICT NOT VALID,
  CONSTRAINT customer_online_payment_account_check
    CHECK (gateway_settings IS NOT NULL AND gateway_secret_id IS NOT NULL AND gateway_is_test_mode IS NOT NULL) NOT VALID
);
ALTER TABLE public.customer_online_payment ENABLE ROW LEVEL SECURITY;
-- the payment sweep asks every minute about the tries still pending (list_waiting_online_payments, 0302): only those, by age
CREATE INDEX customer_online_payment_waiting_idx ON public.customer_online_payment (created_at) WHERE status = 'pending';
