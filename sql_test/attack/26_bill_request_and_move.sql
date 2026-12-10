-- sql_test/attack/26_bill_request_and_move.sql — "Wants bill" and moving a bill to another table (0125, 0126, owner
-- 2026-11-27): who may ask for the bill and move it, another business, the wrong state, bad values, direct writes, a
-- retry, the table rules that hold without the functions (clear when paid, an open bill only on an available place),
-- and the one SYNC LOCK GUARD exception for a customer of a hybrid business (categories A–G).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a statement as the test's own superuser, returning 'ok' or the error's text (for the table rules)
CREATE FUNCTION pg_temp.try(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE p_sql;
  RETURN 'ok';
EXCEPTION WHEN OTHERS THEN RETURN SQLERRM;
END $f$;
CREATE FUNCTION pg_temp.asked(p_b bigint, p_id bigint) RETURNS boolean LANGUAGE sql AS
  $$ SELECT bill_requested_at IS NOT NULL FROM public.reservation WHERE id_business = p_b AND id = p_id $$;

-- ---------------------------------------------------------------- set_bill_request (the waiter)
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.set_bill_request(5001, true)', 'W01 allowed: the waiter marks table 6 "wants bill"');
SELECT is(pg_temp.asked(901, 5001), true, 'W01 ... and the bill keeps when it was asked');
SELECT (SELECT bill_requested_at::text FROM public.reservation WHERE id_business = 901 AND id = 5001) AS first_ask \gset
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.set_bill_request(5001, true)', 'W02 allowed: asked again (a "Try again")');
SELECT is((SELECT bill_requested_at::text FROM public.reservation WHERE id_business = 901 AND id = 5001), :'first_ask', 'W02 ... keeps the first time');
SELECT is(pg_temp.asked(902, 5001), false, 'W03 902''s bill with the same id is untouched (BUSINESS ISOLATION)');
SELECT atk.refused(atk.staff(901, 5002), 'SELECT public.set_bill_request(5001, false)', 'NO_PERMISSION', 'W04 a login without take_orders');
SELECT atk.refused(atk.staff(901, 5004), 'SELECT public.set_bill_request(5001, false)', 'STAFF_INACTIVE', 'W04 a suspended login');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.set_bill_request(5000, true)', 'NO_PERMISSION', 'W04 a customer uses the waiter''s function');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.set_bill_request(999999, true)', 'NOT_FOUND', 'W05 a bill that does not exist');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.set_bill_request(5001, NULL)', 'INVALID_VALUE', 'W05 neither yes nor no');
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.set_bill_request(5001, false)', 'W06 allowed: the mark taken off');
SELECT is(pg_temp.asked(901, 5001), false, 'W06 ... and it is gone');
SELECT is(atk.run(atk.staff(901, 5003), 'UPDATE public.reservation SET bill_requested_at = now() WHERE id = 5001'), '42501',
  'W07 no login writes the field straight into the table (RPC ONLY RULE)');

-- the table clears it once the bill is paid in full, and on close (trg_reservation_clear_bill_request)
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.set_bill_request(5001, true)', 'W08 setup: table 6 asks for the bill');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5001, 1000, 5000, 'cash')$$, 'W08 setup: part paid');
SELECT is(pg_temp.asked(901, 5001), true, 'W08 part paid: it still wants the bill');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5001, 500, 5000, 'cash')$$, 'W08 setup: the rest paid');
SELECT is(pg_temp.asked(901, 5001), false, 'W08 paid in full: "wants bill" ends by itself');
SELECT is(pg_temp.try('UPDATE public.reservation SET bill_requested_at = now() WHERE id_business = 901 AND id = 5001'), 'ok', 'W09 setup: written past the function');
SELECT is(pg_temp.asked(901, 5001), false, 'W09 a paid bill refuses the mark even past the function (DATABASE IS THE GATE)');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'none')$$, 'W10 setup: bill 5001 closed');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.set_bill_request(5001, true)', 'BILL_CLOSED', 'W10 a closed bill');

-- ---------------------------------------------------------------- move_bill
INSERT INTO public.place (id, id_business, number) VALUES (5002, 901, 7), (5003, 901, 8), (5004, 901, 9), (5005, 901, 10);
UPDATE public.place SET status = 'not_available' WHERE id_business = 901 AND id = 5003;
UPDATE public.place SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = 5004;
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.move_bill(5000, 5002)', 'M01 allowed: table 5''s bill moves to the free table 7');
SELECT is((SELECT id_place FROM public.reservation WHERE id_business = 901 AND id = 5000), 5002::bigint, 'M01 ... it sits at table 7 now');
SELECT ok(EXISTS (SELECT 1 FROM public.log WHERE id_business = 901 AND table_name = 'reservation' AND record_id = 5000
  AND details ->> 'from_place' = '5000'), 'M01 ... with its Log row');
SELECT is((atk.val(atk.staff(901, 5001), 'SELECT public.move_bill(5000, 5002)') ->> 'moved')::boolean, false, 'M02 "Try again": already there, nothing changes');
SELECT is((SELECT id_place FROM public.reservation WHERE id_business = 902 AND id = 5000), 5000::bigint, 'M03 902''s bill 5000 never moves (BUSINESS ISOLATION)');
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.open_bill(gen_random_uuid(), 5000, ''on_site'')', 'M04 setup: a new bill at the freed table 5');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.move_bill(5000, %s)', 5000), 'PLACE_TAKEN', 'M04 to a table that has an open bill');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.move_bill(5000, 5003)', 'PLACE_UNAVAILABLE', 'M05 to a table closed for repair');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.move_bill(5000, 5004)', 'PLACE_UNAVAILABLE', 'M05 to a removed table');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.move_bill(5000, 999999)', 'NOT_FOUND', 'M06 to a table that does not exist');
SELECT atk.refused(atk.staff(902, 5001), 'SELECT public.move_bill(5000, 5002)', 'NOT_FOUND', 'M06 902 moves its bill to 901''s table 7');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.move_bill(999999, 5003)', 'NOT_FOUND', 'M06 a bill that does not exist');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.move_bill(NULL, 5002)', 'NOT_FOUND', 'M06 no bill');
SELECT (atk.val(atk.staff(901, 5001), 'SELECT public.open_bill(gen_random_uuid(), NULL, ''takeaway'')') ->> 'id_reservation') AS take \gset
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.move_bill(%s, 5003)', :take), 'ORDER_TYPE_NOT_ALLOWED', 'M07 a takeaway has no table to move from');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.move_bill(5001, 5003)', 'BILL_CLOSED', 'M08 a closed bill');
SELECT atk.refused(atk.staff(901, 5002), 'SELECT public.move_bill(5000, 5003)', 'NO_PERMISSION', 'M09 a login without take_orders');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.move_bill(5000, 5003)', 'NO_PERMISSION', 'M09 a customer');
SELECT is(atk.run(atk.staff(901, 5003), 'UPDATE public.reservation SET id_place = 5003 WHERE id = 5000'), '42501', 'M10 no login moves a bill in the table');
SELECT ok(pg_temp.try('UPDATE public.reservation SET id_place = 5003 WHERE id_business = 901 AND id = 5000') ~ 'not available',
  'M11 the table itself refuses an open bill on a table closed for repair, past the function (DATABASE IS THE GATE)');

-- ---------------------------------------------------------------- ask_for_bill (the customer, cloud)
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.ask_for_bill(901)', 'C01 allowed: c1, seated at 901''s bill 5000, asks for the bill');
SELECT is(pg_temp.asked(901, 5000), true, 'C01 ... the Floor sees "wants bill"');
SELECT atk.refused(atk.cust(atk.c(3)), 'SELECT public.ask_for_bill(901)', 'NOT_SEATED', 'C02 c3 sits at 902, not 901');
SELECT atk.refused(atk.cust(atk.c(5)), 'SELECT public.ask_for_bill(901)', 'NOT_SEATED', 'C02 c5 sits nowhere');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.ask_for_bill(NULL)', 'NOT_FOUND', 'C02 no business (the business lock answers first, 0267)');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.ask_for_bill(901)', 'NO_PERMISSION', 'C03 a staff login uses the customer''s function');
SELECT is(pg_temp.asked(902, 5000), false, 'C04 902''s bill with the same id is untouched');

-- hybrid: the cloud copy is read-only except this one field, and only from ask_for_bill (owner, 2026-11-27)
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.set_bill_request(5000, false)', 'H00 setup: the mark taken off while still on the cloud');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80, true)$$, 'H00 setup: a printer prints bills (BILL PRINT RULE)');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- a test setup step, as Q01 does
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.set_bill_request(5000, true)', 'HYBRID_READ_ONLY', 'H01 the waiter on the cloud copy of a hybrid business');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.move_bill(5000, 5005)', 'HYBRID_READ_ONLY', 'H01 a move to the free table 10 on the cloud copy of a hybrid business');
SELECT ok(pg_temp.try($$SELECT set_config('app.bill_request', 'on', true); UPDATE public.reservation SET order_type = 'takeaway', id_place = NULL
  WHERE id_business = 901 AND id = 5000$$) ~ 'read-only', 'H02 the exception never lets another field through, even with its setting on');
SELECT ok(pg_temp.try('UPDATE public.reservation SET bill_requested_at = now() WHERE id_business = 901 AND id = 5000') ~ 'read-only',
  'H03 without ask_for_bill''s setting the field is read-only too');
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.ask_for_bill(901)', 'H04 allowed: c1 asks for the bill of a hybrid business (the cloud copy)');
SELECT is(pg_temp.asked(901, 5000), true, 'H04 ... saved on the cloud copy');
SELECT is((SELECT bill_print_at FROM public.reservation WHERE id_business = 901 AND id = 5000), NULL::timestamptz,
  'H06 ... and the cloud copy never makes the bill wait for the printer: the shop PC does, when it applies the ask (BILL PRINT RULE)');
SELECT is(COALESCE(current_setting('app.bill_request', true), ''), '', 'H05 the setting never outlives ask_for_bill');
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;

SELECT * FROM finish();
ROLLBACK;
