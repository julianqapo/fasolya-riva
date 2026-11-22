-- booking:
-- -id
-- -id_business
-- -id_place
-- -id_customer
-- -booker_name
-- -booker_phone
-- -booked_for
-- -people_count
-- -status
-- -arrived_at
-- -departure_at
-- -cancelled_at
-- -id_staff
-- -note
-- -created_at
-- -updated_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A calendar entry for a future visit: "table 5, Friday 17:00", "room 12, 3 nights",
--                "clinic visit at 10:00". It holds no money itself; a deposit goes on a bill
--                opened early (BOOKING DEPOSIT RULE, NAMING — Reservation vs booking).
-- USED BY:       bookings page (create_booking, update_booking: 'take_orders'), open_booking_bill,
--                mark_booking_arrived, cancel_booking; the floor screen (derived "reserved").
-- RELATIONSHIPS:
--   place(id_business, id) → booking(id_business, id_place)   (one-to-many)
--   staff(id_business, id) → booking(id_business, id_staff)   (one-to-many)
--   booking(id_business, id) → reservation(id_business, id_booking)   (one-to-one, a deposit bill)
-- FIELDS:
--   id            (bigint) row number
--   id_business   (bigint) the business
--   id_place      (bigint) the place booked; NULL when none is chosen (e.g. a clinic visit)
--   id_customer   (uuid) the app customer who booked; NO FOREIGN KEY (CUSTOMER ID RULE)
--   booker_name   (varchar(200)) name for a walk-in or phone booking
--   booker_phone  (varchar(30)) phone for a walk-in or phone booking
--   booked_for    (timestamptz) when the guest arrives (hotel: check-in)
--   people_count  (integer) how many people
--   status        (booking_status: pending | arrived | cancelled | no_show)
--   arrived_at    (timestamptz) set when it becomes 'arrived'
--   departure_at  (timestamptz) planned departure (hotels); NULL for other types
--   cancelled_at  (timestamptz) set when it becomes 'cancelled' or 'no_show'
--   id_staff      (bigint) who took it or changed its status
--   note          (text)
--   created_at, updated_at (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_booking_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_booking_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/create_booking.sql, rpc/update_booking.sql, rpc/open_booking_bill.sql,
--                rpc/mark_booking_arrived.sql, rpc/cancel_booking.sql
-- RULES:
--   CHECK a booker is known: an app customer, or a name or phone.
--   CHECK an app customer's booking does not also store a name and phone (no copies of personal data).
--   CHECK arrived_at set exactly when 'arrived'; cancelled_at set exactly when 'cancelled' or 'no_show'.
--   CHECK departure after arrival time when given; people_count > 0 when given.
--   A booking never points to its bill; only the bill points to it (NAMING rule 2).
--   Never hard-deleted: cancelled instead.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| For future reservation (status)
--| booking:   (DEFINED IN sql/tables/booking.sql)
--| -id
--| -id_business
--| -id_place
--| -id_customer       (uuid, nullable. Customer.id when booker is a registered app user. NO FOREIGN KEY, see CUSTOMER ID RULE.)
--|   -- Nullable: walk-in and phone bookings have no app account; booker_name / booker_phone are used instead.
--|   -- No foreign key on purpose: Customer exists only on the cloud, so a foreign key would make every local insert that fills it fail (CUSTOMER ID RULE).
--| -booker_name       (nullable. name for walk-in / phone bookings)
--| -booker_phone      (nullable. phone for walk-in / phone bookings)
--| -booked_for        (timestamp. the date and time the customers will arrive)
--| -people_count
--| -status            (ENUM: 'pending', 'arrived', 'cancelled', 'no_show')
--| -arrived_at        (timestamp, nullable. filled when status → 'arrived')
--| -departure_at      (timestamp, nullable. Planned checkout / departure time.
--|                     For HOTEL bookings: set at insert time, together with
--|                     booked_for (check-in), so the price of the stay can be
--|                     calculated in advance as (departure_at − booked_for).
--|                     For RESTAURANT / RETAILER / CLINIC bookings: NULL (no
--|                     defined stay length). The actual departure time, if it
--|                     ever matters, is recorded on the Reservation when the
--|                     customer physically leaves — not on this placeholder.)
--| -cancelled_at      (timestamp, nullable. filled when status → 'cancelled' or 'no_show')
--| -id_staff          (nullable. who marked the status change or took the booking. NULL if system did it)
--| -note
--| -created_at
--| -updated_at        (timestamp, nullable. bumped on any status change)
--|
--| PRIMARY KEY (id_business, id)
--|
--| CHECK (
--|   id_customer IS NOT NULL
--|   OR (booker_name IS NOT NULL OR booker_phone IS NOT NULL)
--| )
--|   -- booker must be identified: either a registered Customer, or name/phone given
--|
--| CHECK (
--|   id_customer IS NULL
--|   OR (booker_name IS NULL AND booker_phone IS NULL)
--| )
--|   -- if linked to a Customer, don't also store duplicate name/phone

CREATE TABLE public.booking (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  id_place     bigint       NULL,
  id_customer  uuid         NULL,
  booker_name  varchar(200) NULL,
  booker_phone varchar(30)  NULL,
  booked_for   timestamptz  NOT NULL,
  people_count integer      NULL,
  status       public.booking_status NOT NULL DEFAULT 'pending',
  arrived_at   timestamptz  NULL,
  departure_at timestamptz  NULL,
  cancelled_at timestamptz  NULL,
  id_staff     bigint       NULL,
  note         text         NULL,
  created_at   timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  updated_at   timestamptz  NULL,
  CONSTRAINT booking_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT booking_place_fkey FOREIGN KEY (id_business, id_place)
    REFERENCES public.place (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT booking_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT booking_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT booking_booker_known_check
    CHECK (id_customer IS NOT NULL OR booker_name IS NOT NULL OR booker_phone IS NOT NULL),
  CONSTRAINT booking_no_copy_check
    CHECK (id_customer IS NULL OR (booker_name IS NULL AND booker_phone IS NULL)),
  CONSTRAINT booking_arrived_check CHECK ((status = 'arrived') = (arrived_at IS NOT NULL)),
  CONSTRAINT booking_cancelled_check
    CHECK ((status IN ('cancelled', 'no_show')) = (cancelled_at IS NOT NULL)),
  CONSTRAINT booking_departure_check CHECK (departure_at IS NULL OR departure_at > booked_for),
  CONSTRAINT booking_people_check CHECK (people_count IS NULL OR people_count > 0)
);

CREATE INDEX booking_place_time_idx ON public.booking (id_business, id_place, booked_for);
