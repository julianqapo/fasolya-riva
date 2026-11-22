-- place:
-- -id
-- -id_business
-- -number
-- -characters
-- -status
-- -is_deleted
-- -deleted_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A spot where a customer is served: a restaurant table, a hotel room, a clinic
--                room, a shop counter. One table for every business type; the screen shows each
--                type's own word (place.restaurant = "Table", place.hotel = "Room").
-- USED BY:       floor / rooms pages (create_place, update_place: 'manage_places'); open_bill,
--                mark_booking_arrived (refuse a removed or not available place); the customer QR.
-- RELATIONSHIPS:
--   place(id_business, id) → reservation(id_business, id_place), booking(id_business, id_place)
--     (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   number       (integer) the place's number, e.g. table 5, room 12
--   characters   (varchar(10)) an optional short label shown with or instead of the number,
--                e.g. 'A12', 'VIP'
--   status       (place_status: available | not_available) not_available = closed for repair.
--                "Reserved" and "seated" are never stored: they are read from booking and
--                reservation (PLACE STATUS — DERIVED)
--   is_deleted   (boolean) true = removed for good; old bills still point to it
--   deleted_at   (timestamptz) when it was removed
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_place_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_place_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/create_place.sql, rpc/update_place.sql, rpc/open_bill.sql,
--                rpc/mark_booking_arrived.sql
-- RULES:
--   CHECK number > 0.
--   CHECK deleted_at is set exactly when is_deleted.
--   Never hard-deleted (SOFT-DELETE RULE): bills and bookings point to it.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| Current reservation (status)
--| place:   (DEFINED IN sql/tables/place.sql)
--|   -- A spot where a customer is served: a restaurant table, a hotel room, a clinic room, a
--|   -- shop counter. One table for every business type. The screen shows each type's own word
--|   -- through translation keys (place.restaurant = "Table", place.hotel = "Room", CLAUDE.md).
--|   -- (Renamed from place: a restaurant-only name made builders think hotels need
--|   -- a separate room table, so hotel bookings would point to a list the hotel never fills.)
--| -id
--| -id_business
--| -number
--| -characters (varchar(10))
--| -status (ENUM: 'available', 'not_available')
--|   # 'available'    = normal, can be booked or seated
--|   # 'not_available' = closed for maintenance / broken / offline
--|   # 'reserved' and 'checked out' are NOT stored here — they are DERIVED:
--|   #   reserved  → EXISTS (booking WHERE id_place=? AND status='pending' AND booked_for >= now())
--|   #   seated    → EXISTS (Reservation WHERE id_place=? AND is_discharged=false)
--|   #               (at most one such bill: the one-open-bill-per-place rule on Reservation)
--|   # The UI shows both by joining bookings/reservations, never by reading this column.
--| -is_deleted (boolean, NOT NULL, default false. true = the table or room was removed for good;
--|             it is no longer shown. SOFT-DELETE RULE: old bills and bookings still point to it.)
--| -deleted_at (timestamp, nullable. filled when is_deleted → true)
--|
--|
--| PRIMARY KEY (id_business, id)

CREATE TABLE public.place (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  number      integer     NOT NULL,
  characters  varchar(10) NULL,
  status      public.place_status NOT NULL DEFAULT 'available',
  is_deleted  boolean     NOT NULL DEFAULT false,
  deleted_at  timestamptz NULL,
  CONSTRAINT place_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT place_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT place_number_check CHECK (number > 0),
  CONSTRAINT place_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);
