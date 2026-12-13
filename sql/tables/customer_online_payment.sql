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
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One row each time a customer tries to pay a bill online, with the business's own provider account
--                (ONLINE PAYMENT GATEWAY RULE, owner 2026-12-13). The cloud is its source of truth in both modes: the
--                provider confirms the payment to the cloud, which always has internet. A cloud business's bill gets its
--                payment row at once; a hybrid business's shop PC fetches each confirmed payment from the cloud and puts it
--                on its own bill, as it does with reservation_order_pending. The customer sees their own payments in the
--                app (the table's Bill tab, and History).
--                Why cloud only: if the payment were kept on the shop PC, a failure there could go unnoticed; on the cloud
--                nothing is lost while the shop is offline. Example: Riva's internet drops while Sara pays 25,000 IQD with
--                ZainCash; the payment waits on the cloud, Sara's phone shows "Paid online", and the shop PC puts it on
--                table 4's bill when the internet is back.
--                A try is started by the customer (start_online_payment), given ZainCash's id and finished by the
--                payment-gateway cloud function, which asks ZainCash itself (0296); the shop PC's fetch comes next
--                (pending-issues.md: Online payments, a business on its shop PC).
-- USED BY:       start_online_payment (insert), set_online_payment_ref, finish_online_payment (update), my_online_payment,
--                get_my_bill (read); the shop PC's fetch comes next (pending-issues.md).
-- RELATIONSHIPS: business.id → customer_online_payment.id_business   (one-to-many)
--                reservation (id_business, id) → customer_online_payment (id_business, id_reservation)   (one-to-many: a bill
--                  may be paid in parts, and a failed try is followed by another)
--                customer.id → customer_online_payment.id_customer   (one-to-many)
--                business_payment_gateway (id_business, id) → customer_online_payment (id_business, id_business_payment_gateway)
--                currency (id_business, id) → customer_online_payment (id_business, id_currency)
--                reservation_transaction (id_business, id) → customer_online_payment (id_business, id_reservation_transaction)
--                  (one-to-one, no foreign key: in hybrid mode the payment row is made on the shop PC and reaches the cloud
--                  later through sync, so the cloud may not have it yet)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                            (bigint) the row
--   id_business                   (bigint) the business being paid
--   id_reservation                (bigint) the bill
--   id_customer                   (uuid) the customer who pays
--   id_business_payment_gateway   (bigint) the business's provider account used
--   amount                        (numeric 19,3) what is paid, worked out by the database from the bill, never sent by the
--                                 phone (MINIMUM INPUT RULE)
--   id_currency                   (bigint) its currency (ZainCash: the business's IQD)
--   status                        (varchar 20) 'pending' (sent to the provider), 'paid', 'failed', 'cancelled' (the
--                                 customer left the provider's page), 'refunded'
--   provider_ref                  (varchar 100) the provider's own id of the payment, once it gave one
--   failure_reason                (varchar 500) the provider's reason, for a failed payment
--   id_reservation_transaction    (bigint) the payment row it put on the bill, once paid and put there
--   created_at                    (timestamptz) when the customer started paying
--   paid_at                       (timestamptz) when the provider confirmed it
--   updated_at                    (timestamptz) last changed
--   request_key                   (uuid) the customer's tap (REQUEST KEY RULE): a "Try again" gives back the same try (0296)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/start_online_payment.sql, rpc/set_online_payment_ref.sql, rpc/finish_online_payment.sql,
--                rpc/my_online_payment.sql, rpc/get_my_bill.sql
-- RULES:
--   PRIMARY KEY (id_business, id), UNIQUE (id) (BUSINESS ISOLATION RULE).
--   UNIQUE (id_customer, request_key): one try per tap (0296).
--   UNIQUE (id_business_payment_gateway, provider_ref): the provider's id is one payment, so a confirmation that arrives
--     twice (the return to the app and the provider's notice) is saved once.
--   CHECK amount > 0.
--   CHECK status IN ('pending', 'paid', 'failed', 'cancelled', 'refunded').
--   CHECK paid_at is set exactly when the status is 'paid' or 'refunded'.
--   CHECK failure_reason only on a failed payment.
--   CHECK id_reservation_transaction only on a payment that was confirmed.
--   CHECK a confirmed payment has its provider_ref.
--   Never deleted: a failed or abandoned try keeps its row, as the customer's and the business's record.
--   No login reads or writes the table: RLS on, no policy, no grant; the customer reads their own through get_my_bill.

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
  CONSTRAINT customer_online_payment_ref_check CHECK (status NOT IN ('paid', 'refunded') OR provider_ref IS NOT NULL)
);
ALTER TABLE public.customer_online_payment ENABLE ROW LEVEL SECURITY;
