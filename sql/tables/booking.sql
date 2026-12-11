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
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id            (bigint) row number
--   id_business   (bigint) the business
--   id_place      (bigint) the place booked; NULL when none is chosen (e.g. a clinic visit)
--   -id_customer       (uuid, nullable. Customer.id when booker is a registered app user. NO FOREIGN KEY, see CUSTOMER ID RULE.)
--     Nullable: walk-in and phone bookings have no app account; booker_name / booker_phone are used instead.
--     No foreign key on purpose: Customer exists only on the cloud, so a foreign key would make every local insert that fills it fail (CUSTOMER ID RULE).
--   -booker_name       (nullable. name for walk-in / phone bookings)
--     Type: varchar(200).
--   -booker_phone      (nullable. phone for walk-in / phone bookings)
--     Type: varchar(30).
--   -booked_for        (timestamp. the date and time the customers will arrive)
--   people_count  (integer) how many people
--   -status            (ENUM: 'pending', 'arrived', 'cancelled', 'no_show')
--   -arrived_at        (timestamp, nullable. filled when status → 'arrived')
--   -departure_at      (timestamp, nullable. Planned checkout / departure time.
--                       For HOTEL bookings: set at insert time, together with
--                       booked_for (check-in), so the price of the stay can be
--                       calculated in advance as (departure_at − booked_for).
--                       For RESTAURANT / RETAILER / CLINIC bookings: NULL (no
--                       defined stay length). The actual departure time, if it
--                       ever matters, is recorded on the Reservation when the
--                       customer physically leaves — not on this placeholder.)
--   -cancelled_at      (timestamp, nullable. filled when status → 'cancelled' or 'no_show')
--   -id_staff          (nullable. who marked the status change or took the booking. NULL if system did it)
--     Type: bigint.
--   note          (text)
--   -created_at
--     Type: timestamptz.
--   -updated_at        (timestamp, nullable. bumped on any status change)
-- TRIGGERS:
--   trg_booking_subscription  BEFORE INSERT, skips sync pushes → triggers/fn_require_subscription_row.sql (on the cloud, a new
--                 row only for a business with paid time left: SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0113)
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_booking_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_booking_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_booking_guard  BEFORE UPDATE → triggers/fn_booking_guard.sql: only a pending booking changes; no cancel with an
--                               open deposit bill (DATABASE IS THE GATE RULE, 0068)
-- FUNCTIONS:     rpc/create_booking.sql, rpc/update_booking.sql, rpc/open_booking_bill.sql,
--                rpc/mark_booking_arrived.sql, rpc/cancel_booking.sql; rpc/list_bookings.sql (reads);
--                triggers/fn_reservation_end_booking.sql (its deposit bill closing ends a pending booking: BOOKING ENDS
--                WITH ITS BILL RULE, 0282)
-- RULES:
--   CHECK arrived_at set exactly when 'arrived'; cancelled_at set exactly when 'cancelled' or 'no_show'.
--   CHECK departure after arrival time when given; people_count > 0 when given.
--   A booking never points to its bill; only the bill points to it (NAMING rule 2).
--   Never hard-deleted: cancelled instead.
--   No two pending or arrived bookings of one place overlap in time when both have an end time (BOOKING OVERLAP
--     RULE): the table refuses it with booking_no_overlap_excl (0067, DATABASE IS THE GATE RULE); create_booking and
--     update_booking check first (0056) so staff get the friendly BOOKING_OVERLAP.
--   RLS: staff read bookings only with take_orders, the owner always (BOOKING READ RULE, 0051). Why: name, phone and
--     note are personal; at a clinic the note is health information.
--   For future reservation (status)
--
--   PRIMARY KEY (id_business, id)
--
--   CHECK (
--     id_customer IS NOT NULL
--     OR (booker_name IS NOT NULL OR booker_phone IS NOT NULL)
--   )
--     booker must be identified: either a registered Customer, or name/phone given
--
--   CHECK (
--     id_customer IS NULL
--     OR (booker_name IS NULL AND booker_phone IS NULL)
--   )
--     if linked to a Customer, don't also store duplicate name/phone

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

-- BOOKING OVERLAP RULE in the table (0067): touching ends are allowed (a range is [start, end)). Needs btree_gist.
ALTER TABLE public.booking ADD CONSTRAINT booking_no_overlap_excl EXCLUDE USING gist (
  id_business WITH =, id_place WITH =, tstzrange(booked_for, departure_at) WITH &&)
  WHERE (status IN ('pending', 'arrived') AND departure_at IS NOT NULL AND id_place IS NOT NULL);
