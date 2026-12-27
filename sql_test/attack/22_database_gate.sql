-- sql_test/attack/22_database_gate.sql — DATABASE IS THE GATE RULE (category E, G). Each rule is tried with a bad row
-- written straight into its table, past the function, the way a function with a bug would write it (as the database
-- owner here, the strongest writer). The table itself must refuse it. The functions' friendly checks are tested in the
-- other files (J05, G20, ...).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
    SET CONSTRAINTS ALL DEFERRED;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    -- 'saved', a guard trigger's code (ERROR LAYERS RULE), or the SQLSTATE of a CHECK / UNIQUE / EXCLUDE
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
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
SELECT is(pg_temp.direct($$UPDATE public.booking SET status = 'pending', cancelled_at = NULL WHERE id_business = 904 AND id = 7006$$), 'BOOKING_NOT_PENDING',
  'T01 a cancelled booking brought back over another one (refused as a final booking; the overlap rule would refuse it too)');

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

-- 0068 / 0069: the rules the audit of 2026-11-23 moved into the tables. Business 902 (clinic) keeps its seed bills open.
-- T03: closed bills. Bill 5000 of 901 is closed by its own function; then lines are written straight into the table.
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":2}]'')', 'T03 setup: two more colas on one line');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 4500, 5000, 'cash')$$, 'T03 setup: bill 5000 closed');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell)
            VALUES (901, 5000, 5000, 1, 0, 0)$$), 'BILL_CLOSED', 'T03 a free line added to a closed bill');
SELECT is(pg_temp.direct($$UPDATE public.reservation_order SET is_done = false WHERE id_business = 901 AND id_reservation = 5000$$), 'BILL_CLOSED',
  'T03 a closed bill''s line set back to not ready');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), 5000,
  jsonb_build_array(jsonb_build_object('id_reservation_order', %s, 'quantity', 1)), true, 'cash', 'wrong drink')$$,
  (SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND parent_order_id IS NULL AND NOT is_deleted
     ORDER BY id DESC LIMIT 1)), 'T03 allowed: returning 1 of 2 colas on a closed bill (the kept cola goes back through the table rule)');
SELECT is((SELECT sum(quantity) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND NOT is_deleted), 2::numeric,
  'T03 ...the bill now holds 2 colas');
-- T04: a new line needs a product that is sold right now
UPDATE public.product SET is_active = false WHERE id_business = 902 AND id = 5000;
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell)
            VALUES (902, 5000, 5000, 1, 0, 1500)$$), 'PRODUCT_UNAVAILABLE', 'T04 a line for a product switched off');
UPDATE public.product SET is_active = true WHERE id_business = 902 AND id = 5000;
-- T05: a customer who owes is never removed; a new debt only on an active customer
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_business_customer => 5000)$$, 'T05 setup: Ahmed owes 1,500');
SELECT is(pg_temp.direct($$UPDATE public.business_customer SET is_deleted = true, is_active = false, deleted_at = now() WHERE id_business = 902 AND id = 5000$$),
  '23514', 'T05 a customer who still owes removed straight in the table');
INSERT INTO public.business_customer (id, id_business, name, is_active) VALUES (7000, 902, 'Suspended', false);
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
            amount_in_base_currency, id_business_customer) VALUES (902, 5001, 5000, 1, 'debt', 1000, 1000, 7000)$$), 'CUSTOMER_INACTIVE',
  'T05 a debt on a suspended customer');
-- T06: a write-off, a forgiven debt and a correction always say why
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
            amount_in_base_currency) VALUES (902, 5000, 5000, 1, 'write_off', 100, 0)$$), '23514', 'T06 a write-off without a note');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
            amount_in_base_currency, id_business_customer, note) VALUES (902, 5001, 5000, 1, 'debt_write_off', 100, 0, 5000, '  ')$$), '23514',
  'T06 a forgiven debt with a blank note');
-- T07: change is cancelled only after its payment
SELECT atk.allowed(atk.staff(902, 5003), 'SELECT public.record_add_take_money(gen_random_uuid(), 10, 5001)', 'T07 setup: $10 in the USD drawer');
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5000, 2000, 5000, 'cash', 1, 5001)$$, 'T07 setup: pay 2,000 IQD, get $1 back');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 902 AND id_reservation = 5000 AND is_change)::int, 1, 'T07 setup: one change row');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
            amount_in_base_currency, id_reversed_transaction) SELECT 902, 5000, 5000, 1, 'refund', 0, 0, id FROM public.reservation_transaction
            WHERE id_business = 902 AND id_reservation = 5000 AND is_change$$), 'CHANGE_LINKED', 'T07 the change cancelled alone');
-- T08: no stock for a dish cooked to order
SELECT is(pg_temp.direct($$INSERT INTO public.product_finish (id_business, id_product, quantity, cost) VALUES (902, 5001, 5, 100)$$),
  'PRODUCT_IS_PREPARED', 'T08 stock for a prepared dish');
SELECT is(pg_temp.direct($$INSERT INTO public.product_finish (id_business, id_product, quantity, cost) VALUES (902, 5000, 5, 100)$$),
  'BATCH_NEEDS_INVOICE', 'T08 a batch with no invoice (STOCK FROM AN INVOICE RULE, 0371)');
-- T09: bookings: final ones stay, and a booking with an open deposit bill is not cancelled
SELECT atk.allowed(atk.staff(903, 5003), 'SELECT public.open_booking_bill(5000)', 'T09 setup: the shop''s booking gets a deposit bill');
SELECT is(pg_temp.direct($$UPDATE public.booking SET status = 'cancelled', cancelled_at = now() WHERE id_business = 903 AND id = 5000$$), 'BOOKING_BILL_OPEN',
  'T09 a booking with an open deposit bill cancelled');
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.cancel_booking(5000, 'cancelled')$$, 'T09 setup: the clinic''s booking is cancelled');
SELECT is(pg_temp.direct($$UPDATE public.booking SET booked_for = booked_for + interval '1 day' WHERE id_business = 902 AND id = 5000$$), 'BOOKING_NOT_PENDING',
  'T09 a cancelled booking moved to another day');
-- T10: places
SELECT is(pg_temp.direct($$UPDATE public.place SET status = 'not_available' WHERE id_business = 902 AND id = 5000$$), 'PLACE_TAKEN',
  'T10 a place with an open bill closed');
SELECT is(pg_temp.direct($$UPDATE public.place SET is_deleted = true, deleted_at = now() WHERE id_business = 902 AND id = 5000$$), 'PLACE_TAKEN',
  'T10 a place with an open bill removed');
INSERT INTO public.place (id, id_business, number, status) VALUES (7000, 902, 70, 'not_available');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation (id, id_business, order_type, id_place) VALUES (7000, 902, 'on_site', 7000)$$), 'PLACE_UNAVAILABLE',
  'T10 a bill opened on a place that is not available');
-- one open bill per place (reservation_open_place_idx): place 5000 of 902 holds open bill 5000 (_setup.sql)
SELECT is(pg_temp.direct($$INSERT INTO public.reservation (id, id_business, order_type, id_place) VALUES (7001, 902, 'on_site', 5000)$$), '23505',
  'T10 a second open bill on a place that already has one');
SELECT is((SELECT pg_catalog.count(*) FROM public.reservation WHERE id_business = 902 AND id_place = 5000 AND NOT is_discharged), 1::bigint,
  'T10 the place still has its one open bill');
-- T11: names in lowercase
SELECT is(pg_temp.direct($$INSERT INTO public.staff (id, id_business, username, password_hash) VALUES (7000, 902, 'Ali', 'x')$$), '23514',
  'T11 a username with capitals');
SELECT is(pg_temp.direct($$UPDATE public.business SET email = 'Owner902@ATK.test' WHERE id = 902$$), '23514', 'T11 a business email with capitals');
-- T12 (cloud): an app order's final status, a gifter, and answers stay as they are
SELECT CASE WHEN to_regclass('public.reservation_order_pending') IS NULL THEN skip('T12 cloud only', 5) ELSE
  is(pg_temp.direct($$INSERT INTO public.reservation_order_pending (id, id_business, order_group, order_type, id_product, quantity, id_customer, status)
       VALUES (7000, 902, gen_random_uuid(), 'takeaway', 5000, 1, '00000000-0000-4000-8000-0000000000c3', 'cancelled')$$), 'saved', 'T12 setup: a cancelled app order')
  || E'\n' || is(pg_temp.direct($$INSERT INTO public.reservation_order_pending (id, id_business, order_group, order_type, id_product, quantity, id_customer, status)
       VALUES (7000, 902, gen_random_uuid(), 'takeaway', 5000, 1, '00000000-0000-4000-8000-0000000000c3', 'cancelled');
       UPDATE public.reservation_order_pending SET status = 'pending' WHERE id_business = 902 AND id = 7000$$), 'NO_PERMISSION',
       'T12 a direct write sends a cancelled order back to waiting')
  || E'\n' || is(pg_temp.direct($$INSERT INTO public.reservation_order_pending (id, id_business, order_group, order_type, id_product, quantity, id_customer, status)
       VALUES (7000, 902, gen_random_uuid(), 'takeaway', 5000, 1, '00000000-0000-4000-8000-0000000000c3', 'cancelled');
       UPDATE public.reservation_order_pending SET status = 'approved' WHERE id_business = 902 AND id = 7000$$), 'ORDER_NOT_PENDING',
       'T12 a cancelled app order set to approved')
  || E'\n' || is(pg_temp.direct($$INSERT INTO public.reservation_order_pending (id, id_business, order_group, order_type, id_product, quantity, id_customer,
         is_gift_wish, id_reservation, id_customer_gifter, id_reservation_gifter)
       VALUES (7001, 902, gen_random_uuid(), 'on_site', 5000, 1, '00000000-0000-4000-8000-0000000000c3', true, 5000, '00000000-0000-4000-8000-0000000000c4', 5001);
       UPDATE public.reservation_order_pending SET id_customer_gifter = '00000000-0000-4000-8000-0000000000c5' WHERE id_business = 902 AND id = 7001$$), 'WISH_TAKEN',
       'T12 a second gifter replaces the first')
  || E'\n' || is(pg_temp.direct($$INSERT INTO public.customer_chat (id, id_business, id_customer_requester, id_customer_receiver, id_reservation_requester,
         id_reservation_receiver, status, answered_at) VALUES (7000, 902, '00000000-0000-4000-8000-0000000000c3', '00000000-0000-4000-8000-0000000000c4', 5000, 5001, 'declined', now());
       UPDATE public.customer_chat SET status = 'accepted' WHERE id_business = 902 AND id = 7000$$), 'STATUS_ALREADY_CHANGED', 'T12 a declined chat turned into accepted')
  END;
SELECT CASE WHEN to_regclass('public.debt_confirmation') IS NULL THEN skip('T12 cloud only') ELSE
  is(pg_temp.direct($$INSERT INTO public.debt_confirmation (id, id_business, id_reservation_transaction, id_customer, status, answered_at)
       SELECT 7000, 902, id, '00000000-0000-4000-8000-0000000000c3', 'denied', now() FROM public.reservation_transaction
        WHERE id_business = 902 AND type = 'debt' AND amount > 0 LIMIT 1;
       UPDATE public.debt_confirmation SET status = 'confirmed' WHERE id_business = 902 AND id = 7000$$), 'DEBT_ALREADY_ANSWERED', 'T12 a denied debt turned into confirmed')
  END;

-- T20 (0075, OWNER ROW RULE): one owner per business, held by the table. The owner triggers are switched off here, as
-- during a sync push, so only the table stands in the way.
ALTER TABLE public.staff DISABLE TRIGGER trg_staff_admin_insert;
SELECT is(pg_temp.direct($$INSERT INTO public.staff (id, id_business, is_admin) VALUES (7900, 901, true)$$), '23505',
  'T20 a second owner row written straight into the table');
SELECT is(pg_temp.direct($$INSERT INTO public.staff (id, id_business, username, password_hash) VALUES (7901, 901, 'zz_t20', 'x')$$), 'saved',
  'T20 allowed: a normal staff member');
ALTER TABLE public.staff ENABLE TRIGGER trg_staff_admin_insert;

-- T21 (0076, 0084, PLACE NUMBER RULE): the functions refuse a second place with the same number and label, and so does the
-- table itself (step 2, 0084)
SELECT atk.refused(atk.owner(901), $$SELECT public.create_place(gen_random_uuid(), 5)$$, 'PLACE_NUMBER_TAKEN', 'T21 a second table 5');
SELECT atk.refused(atk.owner(901), $$SELECT public.update_place(5001, 5, NULL, 'available', false)$$, 'PLACE_NUMBER_TAKEN', 'T21 table 6 renamed to 5');
SELECT atk.allowed(atk.owner(902), $$SELECT public.create_place(gen_random_uuid(), 5, 'X')$$, 'T21 allowed: the same number with another label');
SELECT atk.allowed(atk.owner(903), $$SELECT public.update_place(5000, 5, NULL, 'available', false)$$, 'T21 allowed: a place keeps its own number');
SELECT is(pg_temp.direct($$INSERT INTO public.place (id, id_business, number) VALUES (7950, 901, 5)$$), '23505',
  'T21 a second table 5 written straight into the table (0084)');
SELECT is(pg_temp.direct($$INSERT INTO public.place (id, id_business, number, characters) VALUES (7951, 901, 5, 'x')$$), 'saved',
  'T21 allowed: 5 with another label, written straight in');
SELECT is(pg_temp.direct($$INSERT INTO public.place (id, id_business, number, characters) VALUES (7952, 901, 5, 'x'), (7953, 901, 5, 'X')$$), '23505',
  'T21 5 x and 5 X: the same label in capitals');
SELECT is(pg_temp.direct($$INSERT INTO public.place (id, id_business, number, is_deleted, deleted_at) VALUES (7954, 901, 5, true, now())$$), 'saved',
  'T21 allowed: a removed place does not count');

-- T22 (0083, INPUT SIZE RULE): the tables refuse text that is too long, written straight in past the functions
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, note, id_customer)
  VALUES (901, gen_random_uuid(), 'takeaway', 5001, 1, %L, %L)$$, repeat('x', 501), atk.c(3))), '23514', 'T22 an app order''s note of 501 characters');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, note, id_customer)
  VALUES (901, gen_random_uuid(), 'takeaway', 5001, 1, %L, %L)$$, repeat('x', 500), atk.c(3))), 'saved', 'T22 allowed: a note of 500 characters');
SELECT is(pg_temp.direct(format($$INSERT INTO public.customer_push_subscription (id_customer, endpoint, p256dh, auth_secret, language)
  VALUES (%L, %L, 'k', 'a', 'en')$$, atk.c(3), 'https://fcm.googleapis.com/fcm/send/' || repeat('x', 2000))), '23514', 'T22 a push address of over 2000 characters');
SELECT is(pg_temp.direct(format($$INSERT INTO public.staff_push_subscription (id_business, id_staff, endpoint, p256dh, auth_secret, language)
  VALUES (901, 5003, 'https://fcm.googleapis.com/fcm/send/t22', %L, 'a', 'en')$$, repeat('k', 201))), '23514', 'T22 a staff push key of 201 characters');

-- T23 (0085): an app order only for a product the menu shows. Riva's only menu section (5000) was removed with its
-- products still in it, as a shop could before 0123 (SECTION EMPTY RULE now refuses it: T30); the guard is off only to
-- make that old row
ALTER TABLE public.menu DISABLE TRIGGER trg_menu_guard;
UPDATE public.menu SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = 5000;
ALTER TABLE public.menu ENABLE TRIGGER trg_menu_guard;
SELECT ok(true, 'T23 setup: the restaurant removed its menu section before 0123');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_menu(901)'), '[]'::jsonb, 'T23 setup: the menu shows nothing');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway')$$,
  'PRODUCT_UNAVAILABLE', 'T23 a customer orders a product of the removed section');
SELECT atk.refused(atk.cust(atk.c(2)), 'SELECT public.create_gift_wish(901, 5001)', 'PRODUCT_UNAVAILABLE', 'T23 a gift wish for it (c2 is seated at bill 5001)');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, id_customer)
  VALUES (901, gen_random_uuid(), 'takeaway', 5001, 1, %L)$$, atk.c(3))), 'PRODUCT_UNAVAILABLE', 'T23 and the same order written straight into the table');
-- T24 (0085, CLOSED BUSINESS RULE): a closed business shows no menu and takes no app order
SELECT atk.allowed(atk.owner_email(904), 'SELECT public.close_business()', 'T24 setup: the hotel closes');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.get_menu(904)', 'BUSINESS_CLOSED', 'T24 a customer opens the closed hotel''s menu');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.get_menu(999999)', 'NOT_FOUND', 'T24 a business that does not exist');
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.get_menu(902)', 'T24 allowed: an open business''s menu');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, id_customer)
  VALUES (904, gen_random_uuid(), 'takeaway', 5001, 1, %L)$$, atk.c(3))), 'BUSINESS_CLOSED', 'T24 an app order written straight in for the closed hotel');
-- T25 (0089, CLOSED BILL RULE): a closed bill's lines and discount are refused straight in the tables too. The shop's
-- bill 5000 is closed at 0 (100% off), so the balance check alone would let every one of these through.
SELECT atk.allowed(atk.staff(903, 5003), $$SELECT public.set_discount(5000, NULL, 'percent', 100)$$, 'T25 setup: 100% off');
SELECT atk.allowed(atk.staff(903, 5003), 'SELECT public.close_bill(gen_random_uuid(), 5000)', 'T25 setup: closed at 0');
SELECT is(pg_temp.direct($$UPDATE public.reservation_order SET is_deleted = true WHERE id_business = 903 AND id_reservation = 5000 AND parent_order_id IS NULL$$),
  'BILL_CLOSED', 'T25 a closed bill''s line cancelled straight in the table');
SELECT is(pg_temp.direct($$UPDATE public.reservation_discount SET value = 50 WHERE id_business = 903 AND id_reservation = 5000$$),
  'BILL_CLOSED', 'T25 a closed bill''s discount changed straight in the table');
SELECT is(pg_temp.direct($$DELETE FROM public.reservation_discount WHERE id_business = 903 AND id_reservation = 5000$$),
  'BILL_CLOSED', 'T25 a closed bill''s discount removed straight in the table');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value) VALUES (903, 5001, 5003, 'amount', 100)$$),
  'saved', 'T25 allowed: a discount on an open bill');

-- T26 (0094, SERVER APPROVAL RULE): the table itself lets the cloud's active server change only to the PC that waits,
-- and keeps a waiting request whole and never the active PC
SELECT is(pg_temp.direct($$UPDATE public.business_sync SET id_local_server = gen_random_uuid() WHERE id_business = 902$$), 'SERVER_NOT_PENDING',
  'T26 a server written straight into the table, with no waiting PC');
SELECT is(pg_temp.direct($$UPDATE public.business_sync SET pending_local_server = gen_random_uuid() WHERE id_business = 902$$), '23514',
  'T26 a waiting PC with nobody who asked');
SELECT is(pg_temp.direct($$UPDATE public.business_sync SET pending_local_server = id_local_server, pending_requested_by = 5001,
  pending_requested_at = now() WHERE id_business = 901$$), '23514', 'T26 the waiting PC is the one already active (901 has one)');
SELECT is(pg_temp.direct($$UPDATE public.business_sync SET pending_local_server = gen_random_uuid(), pending_requested_by = 99999,
  pending_requested_at = now() WHERE id_business = 902$$), '23503', 'T26 asked by a staff member who does not exist in this business');
SELECT is(pg_temp.direct($$UPDATE public.business_sync SET id_local_server = NULL WHERE id_business = 902$$), 'saved',
  'T26 allowed: no server at all (go_back_to_cloud)');
-- (0212, SHOP PC SECRET RULE) one PC is one business's server: 901's, also waiting for 902, cannot become 902's in the table itself
SELECT is(pg_temp.direct($$UPDATE public.business_sync SET pending_local_server = 'bbbbbbbb-0000-4000-8000-000000000901', pending_requested_by = 5001,
  pending_requested_at = now() WHERE id_business = 902;
  UPDATE public.business_sync SET id_local_server = pending_local_server, pending_local_server = NULL, pending_requested_by = NULL,
  pending_requested_at = NULL WHERE id_business = 902$$), '23505', 'T26 another business''s PC');

-- T27 (0096, CHANGE GIVEN BACK RULE): a change row whose payment is not cash is refused straight in the table. A change
-- row saved before 0096 can still be cancelled with its payment.
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS t27 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :t27));
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 200000, 5000)$$);
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 100, 5001, 'card')$$, :t27)) ->> 'payment')::bigint AS t27card \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20, 5001, 'cash')$$, :t27)) ->> 'payment')::bigint AS t27cash \gset
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
  payment_method, is_change, id_payment_transaction, amount, amount_in_base_currency) VALUES (901, %s, 5000, 1, 'refund', 'cash', true, %s, -116000, 0)$$,
  :t27, :t27card)), 'CHANGE_NEEDS_CASH', 'T27 cash change for a card payment written straight in the table');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
  payment_method, is_change, id_payment_transaction, amount, amount_in_base_currency) VALUES (901, %s, 5000, 1, 'refund', 'cash', true, %s, -1000, 0)$$,
  :t27, :t27cash)), 'saved', 'T27 allowed: change for a cash payment');
-- (0230) change worth as much as the cash handed over or more, between two currencies, is refused straight in the table:
-- $20 (26,200 IQD) with 30,000 IQD back. Fails on the code before 0230, which saved it.
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
  payment_method, is_change, id_payment_transaction, amount, amount_in_base_currency) VALUES (901, %s, 5000, 1, 'refund', 'cash', true, %s, -30000, 0)$$,
  :t27, :t27cash)), 'INVALID_VALUE', 'T27 change worth more than the dollars handed over, written straight in the table');
-- an old row (saved before 0096): the guard is off only to make it, as an old shop did
ALTER TABLE public.reservation_transaction DISABLE TRIGGER trg_reservation_transaction_change_cash;
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
  id_payment_transaction, amount, amount_in_base_currency) VALUES (901, :t27, 5000, 1, 'refund', 'cash', true, :t27card, -1000, 0);
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS ALL DEFERRED;
ALTER TABLE public.reservation_transaction ENABLE TRIGGER trg_reservation_transaction_change_cash;
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'typed by mistake')$$, :t27card),
  'T27 allowed: an old card payment is cancelled together with its change');

-- T32 (0258, CHANGE GIVEN BACK RULE): a debt payment's change is a negative cash 'debt_payment' row of the same customer
-- and bill as its debt payment, and its debt payment was cash; anything else is refused straight in the table
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS t32 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :t32));
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :t32));
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 5, 5001, 'card')$$, :t32)) ->> 'id')::bigint AS t32card \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 5, 5001, 'cash')$$, :t32)) ->> 'id')::bigint AS t32cash \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1, 5001, 'cash')$$, :t27)) ->> 'payment')::bigint AS t32bill \gset
SELECT atk.val(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('Omar T32', NULL)$$) ->> 'id' AS t32omar \gset
CREATE FUNCTION pg_temp.t32(p_type text, p_pay bigint, p_cust text, p_amount int) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
    payment_method, is_change, id_payment_transaction, amount, amount_in_base_currency, id_business_customer)
    VALUES (901, (SELECT id_reservation FROM public.reservation_transaction WHERE id_business = 901 AND id = %s), 5000, 1, %L, 'cash', true, %s, %s, 0, %s)$$,
    p_pay, p_type, p_pay, p_amount, p_cust)) $f$;
SELECT is(pg_temp.t32('debt_payment', :t32cash, '5000', -1000), 'saved', 'T32 allowed: 1,000 IQD back with Ahmed''s $5 cash debt payment (fails before 0258)');
SELECT is(pg_temp.t32('debt_payment', :t32card, '5000', -1000), 'CHANGE_NEEDS_CASH', 'T32 change for a debt payment by card');
SELECT is(pg_temp.t32('debt_payment', :t32cash, :'t32omar', -1000), 'CHANGE_NEEDS_CASH', 'T32 the change of Ahmed''s debt payment on Omar');
SELECT is(pg_temp.t32('refund', :t32cash, 'NULL', -1000), 'CHANGE_NEEDS_CASH', 'T32 a debt payment''s change as a refund on the bill');
SELECT is(pg_temp.t32('debt_payment', :t32bill, '5000', -1000), 'CHANGE_NEEDS_CASH', 'T32 a bill payment''s change as a debt payment');
SELECT is(pg_temp.t32('debt_payment', :t32cash, '5000', 1000), '23514', 'T32 a positive change row');
SELECT is(pg_temp.t32('debt_payment', :t32cash, '5000', -7000), 'INVALID_VALUE', 'T32 7,000 IQD back for $5 (6,550)');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
    payment_method, amount, amount_in_base_currency, id_business_customer) VALUES (901, %s, 5000, 1, 'debt_payment', 'cash', -1000, 0, 5000)$$, :t32)),
  '23514', 'T32 a negative debt payment that is not change');

-- T28 (0100, INPUT SIZE RULE): the order line table itself refuses a note above 500 characters
SELECT is(pg_temp.direct(format($$UPDATE public.reservation_order SET note = %L WHERE id_business = 902 AND id_reservation = 5001$$, repeat('x', 501))),
  '23514', 'T28 a 501-character line note written straight in the table');
SELECT is(pg_temp.direct(format($$UPDATE public.reservation_order SET note = %L WHERE id_business = 902 AND id_reservation = 5001$$, repeat('x', 500))),
  'saved', 'T28 allowed: 500 characters');

-- T29 (0105, ONE PLACE RULE): the join table itself refuses two open joins of one customer at two businesses
-- (c5 is seated nowhere; both rows in one statement, since each direct write is undone)
SELECT is(pg_temp.direct(format($$INSERT INTO public.join_table (id_business, id_customer, id_reservation) VALUES (903, %1$L, 5000), (902, %1$L, 5000)$$, atk.c(5))),
  '23505', 'T29 two open joins of c5, at 903 and 902, written straight in the table');
SELECT is(pg_temp.direct(format($$INSERT INTO public.join_table (id_business, id_customer, id_reservation, is_discharged, discharged_at)
  VALUES (903, %1$L, 5000, false, NULL), (902, %1$L, 5000, true, now())$$, atk.c(5))), 'saved', 'T29 allowed: one open join and one that already ended');

-- T30 (0123, SECTION EMPTY RULE): a section is removed only when it holds no active product, and no active product is
-- put in a removed section; through the functions (friendly codes) and straight into the tables (the guards)
SELECT atk.refused(atk.owner(903), $$SELECT public.update_menu(5000, '{"en":"Kitchen","ar":"-","syr":"-","ku":"-"}', true)$$,
  'SECTION_NOT_EMPTY', 'T30 remove a section that still holds two products');
SELECT is(pg_temp.direct($$UPDATE public.menu SET is_deleted = true, deleted_at = now() WHERE id_business = 903 AND id = 5000$$),
  'SECTION_NOT_EMPTY', 'T30 the same removal written straight into the table');
SELECT (atk.val(atk.owner(903), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"Bar","ar":"","syr":"","ku":""}')$$) ->> 'id')::bigint AS t30bar \gset
SELECT atk.allowed(atk.owner(903), format($$SELECT public.update_menu(%s, '{"en":"Bar","ar":"","syr":"","ku":""}', true)$$, :t30bar),
  'T30 allowed: an empty section is removed');
SELECT atk.refused(atk.owner(903), format($$SELECT public.create_product(gen_random_uuid(), %s, '{"en":"Beer","ar":"","syr":"","ku":""}', 'piece')$$, :t30bar),
  'NOT_FOUND', 'T30 add a product to the removed section');
SELECT atk.refused(atk.owner(903), format($$SELECT public.update_product(5000, %s, '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'piece', false, true, false)$$, :t30bar),
  'NOT_FOUND', 'T30 move a product into the removed section');
SELECT is(pg_temp.direct(format($$INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared)
  VALUES (903, %s, '{"en":"Beer","ar":"","syr":"","ku":""}', 'piece', false)$$, :t30bar)), 'SECTION_REMOVED', 'T30 a product written straight into the removed section');
SELECT is(pg_temp.direct(format($$UPDATE public.product SET id_menu = %s WHERE id_business = 903 AND id = 5000$$, :t30bar)),
  'SECTION_REMOVED', 'T30 a product moved straight into the removed section');
SELECT is(pg_temp.direct(format($$INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared, is_deleted, deleted_at)
  VALUES (903, %s, '{"en":"Old","ar":"","syr":"","ku":""}', 'piece', false, true, now())$$, :t30bar)), 'saved',
  'T30 allowed: a removed product may point to a removed section (old bills keep both)');
SELECT is(pg_temp.direct($$UPDATE public.menu SET is_deleted = true, deleted_at = now() WHERE id_business = 902 AND id = 5000$$),
  'SECTION_NOT_EMPTY', 'T30 the clinic''s section too (its own products, same ids as 903''s)');
SELECT (atk.val(atk.owner(903), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"Grill","ar":"","syr":"","ku":""}')$$) ->> 'id')::bigint AS t30grill \gset
SELECT (atk.val(atk.owner(903), format($$SELECT public.create_product(gen_random_uuid(), %s, '{"en":"Steak","ar":"","syr":"","ku":""}', 'piece')$$, :t30grill)) ->> 'id')::bigint AS t30steak \gset
SELECT atk.allowed(atk.owner(903), format($$SELECT public.update_product(%s, %s, '{"en":"Steak","ar":"","syr":"","ku":""}', 'piece', true, true, true)$$, :t30steak, :t30grill),
  'T30 allowed: its last product removed first');
SELECT atk.allowed(atk.owner(903), format($$SELECT public.update_menu(%s, '{"en":"Grill","ar":"","syr":"","ku":""}', true)$$, :t30grill),
  'T30 allowed: then the section');
-- 901's section was removed before 0123 with its products still in it (T23): they can still be changed and removed there
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_product(5001, 5000, '{"en":"Dish","ar":"-","syr":"-","ku":"-"}', 'piece', true, false, false)$$,
  'T30 allowed: a product left in a section removed before 0123 is still changed (taken off sale)');
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_product(5001, 5000, '{"en":"Dish","ar":"-","syr":"-","ku":"-"}', 'piece', true, false, true)$$,
  'T30 allowed: and removed');
SELECT is(pg_temp.direct($$INSERT INTO public.menu (id_business, name) VALUES (901, '{"en":"Gone","ar":"","syr":"","ku":""}')$$), 'saved',
  'T30 allowed: a new section in the same business');

-- T31 (0123, NAME FILLED RULE): a section's or product's name says something in at least one language
SELECT atk.refused(atk.owner(903), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"","ar":"","syr":"","ku":""}')$$,
  'NAME_REQUIRED', 'T31 a section with four empty names');
SELECT atk.refused(atk.owner(903), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"   ","ar":" ","syr":"","ku":""}')$$,
  'NAME_REQUIRED', 'T31 a section named only with spaces');
SELECT atk.refused(atk.owner(903), $$SELECT public.update_menu(5000, '{"en":"","ar":"","syr":"","ku":""}', false)$$,
  'NAME_REQUIRED', 'T31 a section renamed to nothing');
SELECT atk.refused(atk.owner(903), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"","ar":"","syr":"","ku":""}', 'piece')$$,
  'NAME_REQUIRED', 'T31 a product with four empty names');
SELECT atk.refused(atk.owner(903), $$SELECT public.update_product(5001, 5000, '{"en":" ","ar":"","syr":"","ku":""}', 'piece', true, true, false)$$,
  'NAME_REQUIRED', 'T31 a product renamed to a space');
SELECT atk.refused(atk.staff(903, 5003), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"","ar":"","syr":"","ku":""}', 'piece')$$,
  'NAME_REQUIRED', 'T31 the same by staff with every permission');
SELECT is(pg_temp.direct($$INSERT INTO public.menu (id_business, name) VALUES (903, '{"en":"","ar":"","syr":"","ku":""}')$$), 'NAME_REQUIRED',
  'T31 a nameless section written straight into the table');
SELECT is(pg_temp.direct($$UPDATE public.product SET name = '{"en":"","ar":"","syr":"","ku":""}' WHERE id_business = 903 AND id = 5000$$), 'NAME_REQUIRED',
  'T31 a product''s name emptied straight in the table');
SELECT is(pg_temp.direct($$INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared) VALUES (903, 5000, '{"en":"","ar":"\t ","syr":"","ku":""}', 'piece', true)$$),
  'NAME_REQUIRED', 'T31 a nameless product written straight into the table');
SELECT atk.allowed(atk.owner(903), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"","ar":"","syr":"","ku":"خواردنەوە"}')$$,
  'T31 allowed: a name in one language only (Kurdish)');
-- a product saved before 0123 with no name (the guard is off only to make it, as an old shop did) can still be removed
ALTER TABLE public.product DISABLE TRIGGER trg_product_menu_guard;
INSERT INTO public.product (id, id_business, id_menu, name, unit, is_prepared) VALUES (7100, 903, 5000, '{"en":"","ar":"","syr":"","ku":""}', 'piece', true);
ALTER TABLE public.product ENABLE TRIGGER trg_product_menu_guard;
SELECT atk.allowed(atk.owner(903), $$SELECT public.update_product(7100, 5000, '{"en":"","ar":"","syr":"","ku":""}', 'piece', true, true, true)$$,
  'T31 allowed: an old nameless product is removed with its name unchanged');

-- E07 PAID DEBT STAYS (0140), straight into the table: a cancellation of a debt that was partly paid is refused by the
-- table's own trigger, whatever writes it. A fresh takeaway bill of 903 (one dish, 15,000) goes on Ahmed's tab and he pays
-- 500 of it; then its debt row is cancelled, or lowered, straight in the table.
SELECT (atk.val(atk.owner(903), 'SELECT public.open_bill(gen_random_uuid(), NULL, ''takeaway'')') ->> 'id_reservation') AS e07bill \gset
SELECT atk.allowed(atk.owner(903), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :e07bill), 'E07 setup: one dish');
SELECT atk.allowed(atk.owner(903), format('SELECT public.close_bill(gen_random_uuid(), %s, ''debt'', NULL, NULL, NULL, 0, NULL, 0, false, 5000)', :e07bill),
  'E07 setup: the bill on Ahmed''s tab');
SELECT atk.allowed(atk.owner(903), format('SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 500, 5000, ''cash'')', :e07bill), 'E07 setup: Ahmed pays 500');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
    amount_in_base_currency, id_reversed_transaction) VALUES (903, %s, 5000, 1, 'debt', -15000, 0, %s)$$, :e07bill,
    (SELECT id FROM public.reservation_transaction WHERE id_business = 903 AND id_reservation = :e07bill AND type = 'debt'))),
  'DEBT_ALREADY_PAID', 'E07 a partly paid debt cancelled straight in the table: refused');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
    amount_in_base_currency, id_business_customer) VALUES (903, %s, 5000, 1, 'debt', -14600, 0, 5000)$$, :e07bill)),
  'DEBT_ALREADY_PAID', 'E07 a negative debt row bigger than what is still owed on the bill: refused');
-- (a negative debt row within what is still owed, MONEY BACK, is allowed: I17 in 07_orders_and_payments)

-- T20 (0239, the name's table rule): a section's or dish's name is exactly en, ar, syr and ku, each a text of at most 120
-- characters, even written past create_menu / update_product (fn_name_valid)
SELECT is(pg_temp.direct($$INSERT INTO public.menu (id, id_business, name)
            VALUES (7100, 901, '{"en":"Bar","ar":"بار","syr":"-","ku":"-","fr":"Bar"}')$$), '23514', 'T20 a section with a fifth language written straight into the table');
SELECT is(pg_temp.direct($$INSERT INTO public.menu (id, id_business, name)
            VALUES (7101, 901, '{"en":{"x":1},"ar":"بار","syr":"-","ku":"-"}')$$), '23514', 'T20 a section whose name is an object, not a text');
SELECT is(pg_temp.direct(format($$UPDATE public.product SET name = %L WHERE id_business = 901 AND id = 5000$$,
            pg_catalog.jsonb_build_object('en', repeat('a', 121), 'ar', 'كولا', 'syr', '-', 'ku', '-'))), '23514', 'T20 a dish name of 121 characters written straight into the table');
SELECT is(pg_temp.direct($$UPDATE public.product SET name = '{"en":["Cola"],"ar":"كولا","syr":"-","ku":"-"}' WHERE id_business = 901 AND id = 5000$$),
            '23514', 'T20 a dish name that is a list');
SELECT is(pg_temp.direct(format($$UPDATE public.product SET name = %L WHERE id_business = 901 AND id = 5000$$,
            pg_catalog.jsonb_build_object('en', repeat('a', 120), 'ar', 'كولا', 'syr', '', 'ku', ''))), 'saved', 'T20 allowed: 120 characters, empty languages');

SELECT * FROM finish();
ROLLBACK;
