-- join_table:
-- -id
-- -id_business
-- -id_customer
-- -id_reservation
-- -is_discharged
-- -created_at
-- -discharged_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One row per customer who joined a bill by scanning its QR code (on-site only).
--                Created only by the cloud (JOIN TABLE OWNERSHIP RULE); a join ends only through
--                fn_discharge_join_row (LEAVING RULE). Rows are kept forever: they are the proof
--                for a debt on an app customer (DEBT FROM JOIN RULE).
-- USED BY:       join_reservation, leave_table, checkout_order (the caller's bill), gift wishes,
--                chat, the Customer RLS policy, the local server's debt check (read only).
-- RELATIONSHIPS:
--   reservation(id_business, id) → join_table(id_business, id_reservation)   (one-to-many)
-- FIELDS:
--   id              (bigint) the join number (also the handle other customers use, PERSON PICK RULE)
--   id_business     (bigint) the business
--   id_customer     (uuid) = auth.uid() of the customer who joined
--   id_reservation  (bigint) the bill
--   is_discharged   (boolean) this customer left this bill
--   created_at      (timestamptz)
--   discharged_at   (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/join_reservation.sql, rpc/leave_table.sql, rpc/fn_discharge_join_row.sql,
--                rpc/fn_discharge_join_tables.sql, rpc/read_bill_joins.sql
-- RULES:
--   UNIQUE (id_business, id_customer) WHERE NOT is_discharged: one open table per customer at a
--     business. join_reservation also ends the customer's open joins at every other business
--     first, because a person is in one place at a time.
--   CHECK discharged_at set exactly when is_discharged.
--   INDEX (id_business, id_reservation, id_customer) for the debt check.
--   Never hard-deleted.

CREATE TABLE public.join_table (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_customer    uuid        NOT NULL,
  id_reservation bigint      NOT NULL,
  is_discharged  boolean     NOT NULL DEFAULT false,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  discharged_at  timestamptz NULL,
  CONSTRAINT join_table_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT join_table_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT join_table_discharged_check CHECK (is_discharged = (discharged_at IS NOT NULL))
);

CREATE UNIQUE INDEX join_table_one_open_idx ON public.join_table (id_business, id_customer) WHERE NOT is_discharged;
CREATE INDEX join_table_bill_customer_idx ON public.join_table (id_business, id_reservation, id_customer);
CREATE INDEX join_table_customer_idx ON public.join_table (id_customer) WHERE NOT is_discharged;
