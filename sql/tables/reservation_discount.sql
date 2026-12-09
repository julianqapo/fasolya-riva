-- reservation_discount:
-- -id
-- -id_business
-- -id_reservation
-- -id_staff
-- -type
-- -value
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The one discount on a bill, by amount or percent. Changing it recomputes the
--                bill's final_total; the app never writes the total.
-- USED BY:       bill screen (set_discount, remove_discount: 'corrections', 0262); refund_bill; return_items (shrinks
--                an 'amount' discount, RETURN DISCOUNT RULE).
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_discount(id_business, id_reservation)   (one-to-one)
--   staff(id_business, id) → reservation_discount(id_business, id_staff)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id              (bigint) row number
--   id_business     (bigint) the business
--   id_reservation  (bigint) the bill
--   id_staff        (bigint) who gave it
--   -type (ENUM: 'amount', 'percent')
--       amount = take this many BASE-currency units off
--       percent = take this % off
--   -value (numeric(19,3), never 0: an amount as typed (MONEY IS A NUMBER RULE), or a percent above 0 and at most 100, decimals allowed: 12.5)
--   created_at      (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_reservation_discount_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_reservation_discount_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_reservation_discount_recompute  AFTER INSERT OR UPDATE OR DELETE → triggers/fn_reservation_recompute_discount.sql
--   trg_reservation_discount_guard  BEFORE INSERT OR UPDATE OR DELETE → triggers/fn_reservation_discount_guard.sql (a
--                               closed bill's discount changes only through refund_bill or return_items, CLOSED BILL RULE)
-- FUNCTIONS:     rpc/set_discount.sql, rpc/remove_discount.sql, rpc/refund_bill.sql, rpc/return_items.sql
-- RULES:
--   May be hard-deleted only while the bill is open (SOFT-DELETE RULE). On a closed bill it is
--     written only by refund_bill and return_items (CLOSED BILL RULE, trg_reservation_discount_guard);
--     the balance check alone missed a change that keeps the total (a bill at 0).
--   PRIMARY KEY (id_business, id)
--   UNIQUE (id_business, id_reservation)          # only one discount per reservation
--   CHECK (value > 0 AND (type = 'amount' OR value <= 100))   # a percent may have decimals: 12.5 is 12.5% (MONEY IS A NUMBER RULE)
--
--   Note: INSERT / UPDATE / DELETE on this table fires fn_reservation_recompute_discount (AFTER),
--   which recomputes Reservation.final_total and final_profit (trigger B). On a closed bill a
--   discount change fails unless the same call gives the money back: refund_bill, and
--   return_items when items come back (CLOSED BILL BALANCE RULE, RETURN DISCOUNT RULE). The app never writes Reservation.final_total when applying a
--   discount.

CREATE TABLE public.reservation_discount (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_reservation bigint      NOT NULL,
  id_staff       bigint      NOT NULL,
  type           public.discount_type NOT NULL,
  value          numeric(19,3)      NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_discount_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_discount_bill_key UNIQUE (id_business, id_reservation),
  CONSTRAINT reservation_discount_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discount_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discount_value_check CHECK (value > 0 AND (type = 'amount' OR value <= 100))
);
