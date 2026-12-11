-- sql_test/attack/85_booking_ends_with_its_bill.sql — BOOKING ENDS WITH ITS BILL RULE (0282): when a booking's deposit bill
-- closes (reservation.is_discharged = true) while booking.status = 'pending', the booking ends: 'cancelled' before
-- booking.booked_for, 'no_show' after it. Before 0282 it stayed 'pending', held its table and time, and could take no deposit.
-- Restaurant 901: places 5000 and 5001, base IQD 5000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.status(p_id bigint) RETURNS text LANGUAGE sql AS
  $$ SELECT status::text FROM public.booking WHERE id_business = 901 AND id = p_id $$;
CREATE FUNCTION pg_temp.bill_of(p_id bigint) RETURNS bigint LANGUAGE sql AS
  $$ SELECT id FROM public.reservation WHERE id_business = 901 AND id_booking = p_id $$;

-- ── BE01: a deposit paid, then given back by closing its bill, before the booking's time: the booking is cancelled ──────
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_booking(gen_random_uuid(), 5001, now() + interval '3 days', 2, 'Guest', NULL,
  now() + interval '3 days 2 hours')$$) ->> 'id')::bigint AS bk1 \gset
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.open_booking_bill(%s)', :bk1), 'BE01 setup: the deposit bill opens');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash')$$, pg_temp.bill_of(:bk1)),
  'BE01 setup: a 20,000 deposit');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'cash', p_refund_id_currency => 5000)$$,
  pg_temp.bill_of(:bk1)), 'BE01: the deposit bill closes, the 20,000 given back');
SELECT is(pg_temp.status(:bk1), 'cancelled', 'BE01: booking.status = cancelled (before: pending)');
SELECT ok((SELECT cancelled_at IS NOT NULL AND id_staff IS NULL FROM public.booking WHERE id_business = 901 AND id = :bk1),
  'BE01: booking.cancelled_at filled, booking.id_staff empty (the system ended it)');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.create_booking(gen_random_uuid(), 5001, now() + interval '3 days', 2, 'Guest', NULL,
  now() + interval '3 days 2 hours')$$, 'BE01: a new booking at the same table and time (before: BOOKING_OVERLAP)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_booking(%s, 'cancelled')$$, :bk1), 'BOOKING_NOT_PENDING',
  'BE01: the ended booking is not cancelled a second time');

-- ── BE02: the deposit bill closes after the booking's time, the guest never came: no-show ───────────────────────────────
-- a booking whose time has passed: no function books in the past, so time passing is made by moving booked_for back
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_booking(gen_random_uuid(), 5001, now() + interval '6 days', 2, 'Late', NULL)$$)
  ->> 'id')::bigint AS bk2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.open_booking_bill(%s)', :bk2), 'BE02 setup: the deposit bill opens');
UPDATE public.booking SET booked_for = now() - interval '1 hour' WHERE id_business = 901 AND id = :bk2;
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.close_bill(gen_random_uuid(), %s)', pg_temp.bill_of(:bk2)),
  'BE02: the deposit bill closes after the booking''s time');
SELECT is(pg_temp.status(:bk2), 'no_show', 'BE02: booking.status = no_show');

-- ── BE03: an arrived booking keeps 'arrived' when its bill closes ───────────────────────────────────────────────────────
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_booking(gen_random_uuid(), 5001, now() + interval '9 days', 2, 'Came', NULL)$$)
  ->> 'id')::bigint AS bk3 \gset
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.open_booking_bill(%s)', :bk3), 'BE03 setup: the deposit bill opens');
SELECT (atk.val(atk.owner(901), $$SELECT public.create_place(gen_random_uuid(), 41)$$) ->> 'id')::bigint AS p41 \gset
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.mark_booking_arrived(%s, %s)', :bk3, :p41), 'BE03 setup: the guests arrive at a free table');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.close_bill(gen_random_uuid(), %s)', pg_temp.bill_of(:bk3)), 'BE03: the bill closes');
SELECT is(pg_temp.status(:bk3), 'arrived', 'BE03: booking.status stays arrived');

-- ── BE04: a bill with no booking closes and no booking changes ──────────────────────────────────────────────────────────
SELECT (SELECT count(*) FROM public.booking WHERE id_business = 901 AND status = 'pending') AS pend \gset
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5001,"quantity":1}]')$$,
  'BE04 setup: a dish on table 5''s bill');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), 5000, %s, 5000, 'cash')$$,
  (SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'BE04 setup: the bill paid');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.close_bill(gen_random_uuid(), 5000)', 'BE04: an ordinary table bill closes');
SELECT is((SELECT count(*) FROM public.booking WHERE id_business = 901 AND status = 'pending'), :pend::bigint, 'BE04: no booking changed');
SELECT is(pg_temp.status(5000), 'pending', 'BE04: booking 5000 (its own bill never opened) still pending');

-- ── BE05: the rule is held by the table: the trigger is attached and skips only sync pushes ─────────────────────────────
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_reservation_end_booking' AND tgrelid = 'public.reservation'::regclass
  AND tgenabled = 'O'), 'BE05 GUARD the trigger is on reservation');

SELECT is(atk.drift(), '', 'BE: every cache still matches its rows');
SELECT * FROM finish();
ROLLBACK;
