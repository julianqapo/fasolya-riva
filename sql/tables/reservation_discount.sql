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
-- USED BY:       bill screen (set_discount, remove_discount: 'give_discount'); refund_bill.
-- RELATIONSHIPS:
--   reservation(id_business, id) → reservation_discount(id_business, id_reservation)   (one-to-one)
--   staff(id_business, id) → reservation_discount(id_business, id_staff)
-- FIELDS:
--   id              (bigint) row number
--   id_business     (bigint) the business
--   id_reservation  (bigint) the bill
--   id_staff        (bigint) who gave it
--   type            (discount_type: amount | percent)
--   value           (bigint) amount: base-currency units off; percent: 1–100
--   created_at      (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_reservation_discount_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_reservation_discount_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_reservation_discount_recompute  AFTER INSERT OR UPDATE OR DELETE → triggers/fn_reservation_recompute_discount.sql
-- FUNCTIONS:     rpc/set_discount.sql, rpc/remove_discount.sql, rpc/refund_bill.sql
-- RULES:
--   UNIQUE (id_business, id_reservation): no stacking.
--   CHECK value > 0, 1–100 for a percent.
--   May be hard-deleted only while the bill is open (SOFT-DELETE RULE); on a closed bill the
--     change fails the balance check.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| reservation_discount:   (DEFINED IN sql/tables/reservation_discount.sql)
--| -id
--| -id_business
--| -id_reservation
--| -id_staff
--| -type (ENUM: 'amount', 'percent')
--|     amount = take this many BASE-currency units off
--|     percent = take this % off
--| -value (bigint, never 0. If type is percent, it must be between 1 and 100)
--| -created_at
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business, id_reservation)          # only one discount per reservation
--| CHECK (type = 'amount' OR (type = 'percent' AND value BETWEEN 1 AND 100))
--| CHECK (value > 0)
--|
--| Note: INSERT / UPDATE / DELETE on this table fires fn_reservation_recompute_discount (AFTER),
--| which recomputes Reservation.final_total and final_profit (trigger B). On a closed bill a
--| discount change fails unless the same call gives the money back: refund_bill
--| (CLOSED BILL BALANCE RULE). The app never writes Reservation.final_total when applying a
--| discount.

CREATE TABLE public.reservation_discount (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_reservation bigint      NOT NULL,
  id_staff       bigint      NOT NULL,
  type           public.discount_type NOT NULL,
  value          bigint      NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reservation_discount_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT reservation_discount_bill_key UNIQUE (id_business, id_reservation),
  CONSTRAINT reservation_discount_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discount_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT reservation_discount_value_check CHECK (value > 0 AND (type = 'amount' OR value <= 100))
);
