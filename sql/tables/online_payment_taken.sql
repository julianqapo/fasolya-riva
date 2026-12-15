-- online_payment_taken:
-- -id
-- -id_business
-- -id_customer_online_payment
-- -result
-- -created_at
--
-- EXISTS ON:     local only
-- PURPOSE:       One row per customer online payment the shop PC took from the cloud (ONLINE PAYMENT GATEWAY RULE points 7
--                and 12), kept for good, with the answer it gave. Why: the shop PC takes a paid payment, then tells the cloud
--                "taken" (mark_online_payments_taken). If the internet drops between the two, the cloud lists the payment
--                again. The request key (REQUEST KEY RULE) remembers it only 2 days (cleanup_request_keys); this row never
--                goes. Example (audit #7, owner 2026-12-15): Ahmed owes 30,000 and pays 10,000 with ZainCash; the shop PC takes
--                it off his debt and the internet drops for 3 days; when it is back, the cloud lists payment 812 again, the
--                shop PC finds it here, takes nothing, and his debt stays 20,000, not 10,000.
-- USED BY:       rpc/apply_online_payment.sql, rpc/apply_online_debt_payment.sql (the shop PC program,
--                shop-pc/server/src/cloud/online-payments.ts)
-- RELATIONSHIPS: business.id → online_payment_taken.id_business   (one-to-many)
--                customer_online_payment.id (cloud only) → online_payment_taken.id_customer_online_payment, a plain id with
--                no foreign key, since that table is not on the shop PC (as reservation_transaction.id_debt_request)
-- FIELDS:
--   id                          (bigint) row number on this shop PC
--   id_business                 (bigint) the business (the shop PC's own)
--   id_customer_online_payment  (bigint) the cloud's payment id
--   result                      (jsonb) what the function answered the first time ({"applied": true,
--                               "id_reservation_transaction"} or {"applied": false, "reason"}), answered again
--   created_at                  (timestamptz) when the shop PC took it
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/apply_online_payment.sql, rpc/apply_online_debt_payment.sql (read it first; insert one row when they
--                take a payment, applied or not)
-- RULES:
--   UNIQUE (id_business, id_customer_online_payment): a payment is taken once, by a bill or a debt, never both. Why: the
--     same payment taken twice counts the customer's money twice.
--   Also a payment that went on no row (the bill closed, the debt already paid) is kept, so it is never taken later
--     either. Example: Ahmed's debt was paid in cash meanwhile; his 10,000 is "not owed" today and stays so, even if the
--     cloud lists it again a week later.
--   PRIMARY KEY (id_business, id): the same key shape as every business table.
--   Not synced and local only: only the shop PC takes payments from the cloud; on the cloud the payment's own row is the
--     record (customer_online_payment.taken_at).
--   Never deleted: a row per online payment is small, and a deleted one is exactly the 2-day gap this table closes.
--   RLS on, no policy, no grant: no login reads it.

CREATE TABLE public.online_payment_taken (
  id                         bigserial   NOT NULL,
  id_business                bigint      NOT NULL,
  id_customer_online_payment bigint      NOT NULL,
  result                     jsonb       NOT NULL,
  created_at                 timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT online_payment_taken_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT online_payment_taken_key UNIQUE (id_business, id_customer_online_payment),
  CONSTRAINT online_payment_taken_id_check CHECK (id_customer_online_payment > 0),
  -- a business is never deleted
  CONSTRAINT online_payment_taken_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);

ALTER TABLE public.online_payment_taken ENABLE ROW LEVEL SECURITY;
