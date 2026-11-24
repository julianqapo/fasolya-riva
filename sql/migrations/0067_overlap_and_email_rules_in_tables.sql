-- 0067_overlap_and_email_rules_in_tables
--
-- RUNS ON: both
-- WHAT:    The two rules that only the functions checked are now held by the tables themselves (DATABASE IS THE GATE
--          RULE):
--          - booking: an exclusion constraint. Two bookings of one place that are pending or arrived and have a departure
--            time can never overlap (touching ends are allowed: tstzrange is [start, end)). Needs btree_gist.
--          - supplier: a unique index on (id_business, lower(email)) for suppliers not deleted. Two of them can never
--            differ only by capital letters. The exact-match index stays (schema changes are additive).
--          Before adding them it checks the rows already saved and stops with a list of the rows that break them, so it
--          never fails halfway (SAFE CONSTRAINT RULE: an exclusion constraint and a unique index cannot be NOT VALID).
--          The functions still check first, so people get the friendly codes (BOOKING_OVERLAP, EMAIL_TAKEN); the table
--          refuses whatever gets past a function (a future bug, a new function, a sync push).
-- WHY:     BOOKING OVERLAP RULE and LOOK-ALIKE NAME RULE were step 1 of the SAFE CONSTRAINT RULE (functions only), with
--          the table rules waiting until every shop ran 0056 and 0057 (pending-issues #1 and #2, now removed). No shop
--          runs the app yet, so nothing waits. Example: next year a "move booking" button gets a new function that forgets
--          the check; room 12 is booked Mon–Wed and Tue–Thu, both guests pay deposits. Now the table refuses the second.
-- MATCHES: sql/tables/booking.sql, sql/tables/supplier.sql, sql/RULES.md BOOKING OVERLAP RULE, LOOK-ALIKE NAME RULE,
--          DATABASE IS THE GATE RULE

CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA extensions;

DO $$
DECLARE v text;
BEGIN
  SELECT string_agg(pg_catalog.format('business %s place %s: bookings %s and %s', a.id_business, a.id_place, a.id, b.id), '; ') INTO v
    FROM public.booking a JOIN public.booking b ON b.id_business = a.id_business AND b.id_place = a.id_place AND b.id > a.id
   WHERE a.status IN ('pending', 'arrived') AND b.status IN ('pending', 'arrived') AND a.departure_at IS NOT NULL AND b.departure_at IS NOT NULL
     AND a.booked_for < b.departure_at AND b.booked_for < a.departure_at;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'overlapping bookings must be resolved first (cancel one of each pair): %', v; END IF;
  SELECT string_agg(pg_catalog.format('business %s: suppliers %s share the email %s', id_business, ids, e), '; ') INTO v
    FROM (SELECT id_business, pg_catalog.lower(email) e, string_agg(id::text, ', ') ids FROM public.supplier
           WHERE NOT is_deleted AND email IS NOT NULL GROUP BY id_business, pg_catalog.lower(email) HAVING count(*) > 1) x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'look-alike supplier emails must be merged first: %', v; END IF;
END $$;

ALTER TABLE public.booking ADD CONSTRAINT booking_no_overlap_excl EXCLUDE USING gist (
  id_business WITH =, id_place WITH =, tstzrange(booked_for, departure_at) WITH &&)
  WHERE (status IN ('pending', 'arrived') AND departure_at IS NOT NULL AND id_place IS NOT NULL);

CREATE UNIQUE INDEX supplier_email_lower_key ON public.supplier (id_business, pg_catalog.lower(email))
  WHERE NOT is_deleted AND email IS NOT NULL;
