-- sql_test/attack/22_database_gate.sql — DATABASE IS THE GATE RULE (category E, G). Each rule is tried with a bad row
-- written straight into its table, past the function, the way a function with a bug would write it (as the database
-- owner here, the strongest writer). The table itself must refuse it. The functions' friendly checks are tested in the
-- other files (J05, G20, ...).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
    SET CONSTRAINTS ALL DEFERRED;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    RETURN CASE v_state WHEN 'P0999' THEN 'saved' ELSE v_state END;
  END;
END $f$;

-- T01 (0067, BOOKING OVERLAP RULE): room 5000 of the hotel is booked Mon 14:00 – Wed 12:00
INSERT INTO public.booking (id, id_business, id_place, booker_name, booked_for, departure_at)
VALUES (7000, 904, 5000, 'Ali', '2027-01-04 14:00+03', '2027-01-06 12:00+03');
SELECT is(pg_temp.direct($$INSERT INTO public.booking (id, id_business, id_place, booker_name, booked_for, departure_at)
            VALUES (7001, 904, 5000, 'Huda', '2027-01-05 14:00+03', '2027-01-07 12:00+03')$$), '23P01', 'T01 an overlapping booking written straight into the table');
SELECT is(pg_temp.direct($$INSERT INTO public.booking (id, id_business, id_place, booker_name, booked_for, departure_at)
            VALUES (7002, 904, 5000, 'Huda', '2027-01-06 12:00+03', '2027-01-07 12:00+03')$$), 'saved', 'T01 allowed: the next stay starts when the first ends');
SELECT is(pg_temp.direct($$INSERT INTO public.booking (id, id_business, id_place, booker_name, booked_for, departure_at, status, cancelled_at)
            VALUES (7003, 904, 5000, 'Omar', '2027-01-05 14:00+03', '2027-01-07 12:00+03', 'cancelled', now())$$), 'saved', 'T01 allowed: a cancelled booking does not hold the room');
SELECT is(pg_temp.direct($$INSERT INTO public.booking (id, id_business, id_place, booker_name, booked_for, departure_at)
            VALUES (7004, 903, 5000, 'Sara', '2027-01-05 14:00+03', '2027-01-07 12:00+03')$$), 'saved', 'T01 allowed: the same place id in another business');
SELECT is(pg_temp.direct($$INSERT INTO public.booking (id, id_business, id_place, booker_name, booked_for)
            VALUES (7005, 904, 5000, 'Table', '2027-01-05 20:00+03')$$), 'saved', 'T01 allowed: a booking with no end time (a restaurant table)');
INSERT INTO public.booking (id, id_business, id_place, booker_name, booked_for, departure_at, status, cancelled_at)
VALUES (7006, 904, 5000, 'Old', '2027-01-05 10:00+03', '2027-01-05 18:00+03', 'cancelled', now());
SELECT is(pg_temp.direct($$UPDATE public.booking SET status = 'pending', cancelled_at = NULL WHERE id_business = 904 AND id = 7006$$), '23P01',
  'T01 a cancelled booking brought back over another one');

-- T02 (0067, LOOK-ALIKE NAME RULE): supplier emails ignore capitals
INSERT INTO public.supplier (id, id_business, name, email) VALUES (7000, 901, 'Noor', 'sales@noor.com');
SELECT is(pg_temp.direct($$INSERT INTO public.supplier (id, id_business, name, email) VALUES (7001, 901, 'Noor 2', 'Sales@NOOR.com')$$), '23505',
  'T02 a look-alike supplier email written straight into the table');
SELECT is(pg_temp.direct($$UPDATE public.supplier SET email = 'SALES@noor.com' WHERE id_business = 901 AND id = 5000$$), '23505',
  'T02 another supplier changed to the look-alike email');
SELECT is(pg_temp.direct($$INSERT INTO public.supplier (id, id_business, name, email) VALUES (7002, 902, 'Noor', 'Sales@Noor.com')$$), 'saved',
  'T02 allowed: another business');
UPDATE public.supplier SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = 7000;
SELECT is(pg_temp.direct($$INSERT INTO public.supplier (id, id_business, name, email) VALUES (7003, 901, 'Noor new', 'Sales@Noor.com')$$), 'saved',
  'T02 allowed: the email of a deleted supplier is free again');

SELECT * FROM finish();
ROLLBACK;
