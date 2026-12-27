-- sql_test/attack/08_bookings_and_deletion.sql — categories J (bookings) and L (deletion, history, closing).
-- Booking 5000 (pending, table 5000) in each business; table 5000 has open bill 5000, table 5001 has bill 5001.
-- SOFT-DELETE RULE, CUSTOMER ACCOUNT DELETION RULE, CLOSED BUSINESS RULE.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- J05 (0056, BOOKING OVERLAP RULE): the hotel (904) books place 5001 (room) Monday 14:00 to Wednesday 12:00
SELECT (now()::date + 7 + time '14:00')::timestamptz AS mon, (now()::date + 9 + time '12:00')::timestamptz AS wed,
       (now()::date + 8 + time '14:00')::timestamptz AS tue, (now()::date + 10 + time '12:00')::timestamptz AS thu \gset
SELECT (atk.val(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5001, %L, 2, 'Mr Ali', NULL, %L)$$, :'mon', :'wed')) ->> 'id') AS bk_ali \gset
SELECT atk.refused(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5001, %L, 1, 'Mrs Huda', NULL, %L)$$, :'tue', :'thu'),
  'BOOKING_OVERLAP', 'J05 room 12 booked Tuesday-Thursday over Monday-Wednesday: refused, nothing saved');
SELECT atk.refused(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5001, %L, 1, 'Inside', NULL, %L)$$,
  (:'tue'::timestamptz), (:'tue'::timestamptz + interval '1 hour')), 'BOOKING_OVERLAP', 'J05 a stay inside the other one');
SELECT atk.allowed(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5001, %L, 1, 'Next guest', NULL, %L)$$, :'wed', :'thu'),
  'J05 allowed: the next stay starts exactly when the first ends');
SELECT atk.allowed(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5000, %L, 1, 'Other room', NULL, %L)$$, :'tue', :'thu'),
  'J05 allowed: the same time in another room');
SELECT atk.allowed(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5001, %L, 4, 'No end time', NULL)$$, :'tue'),
  'J05 allowed: a booking without an end time (a restaurant table) is never refused');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5001, %L, 1, 'Other business', NULL, %L)$$, :'tue', :'thu'),
  'J05 allowed: another business''s place 5001 at the same time');
SELECT (atk.val(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5000, %L, 1, 'Later', NULL, %L)$$,
  (:'thu'::timestamptz + interval '1 day'), (:'thu'::timestamptz + interval '2 days'))) ->> 'id') AS bk_later \gset
SELECT atk.refused(atk.staff(904, 5001), format($$SELECT public.update_booking(%s, 5001, %L, 1, 'Later', NULL, %L, NULL)$$, :bk_later, :'tue', :'thu'),
  'BOOKING_OVERLAP', 'J05 moving a booking onto a taken room and time');
SELECT atk.allowed(atk.staff(904, 5001), format($$SELECT public.update_booking(%s, 5001, %L, 3, 'Mr Ali', NULL, %L, 'late arrival')$$, :bk_ali, :'mon', :'wed'),
  'J05 allowed: changing a booking does not clash with itself');
SELECT atk.allowed(atk.staff(904, 5001), format($$SELECT public.cancel_booking(%s, 'cancelled', 'changed plans')$$, :bk_ali), 'J05 setup: Mr Ali cancels');
SELECT atk.allowed(atk.staff(904, 5001), format($$SELECT public.create_booking(gen_random_uuid(), 5001, %L, 1, 'Mrs Huda', NULL, %L)$$, :'mon', :'wed'),
  'J05 allowed: a cancelled booking frees its nights (Mrs Huda takes Mr Ali''s Monday-Wednesday)');
SELECT ok((SELECT bool_and(prosrc ~ 'fn_booking_overlap_check\(') FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND proname IN ('create_booking', 'update_booking')), 'J05 GUARD both booking functions still check overlaps');
SELECT is(has_function_privilege('authenticated', 'public.fn_booking_overlap_check(bigint, bigint, timestamptz, timestamptz, bigint)', 'EXECUTE'),
  false, 'J05 GUARD the check is internal: no login calls it');

-- J04: the deposit bill of a booking is opened once
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.open_booking_bill(5000)', 'J04 allowed: open the deposit bill');
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.open_booking_bill(5000)', 'J04 a second tablet opens it too: same bill back');
SELECT is((SELECT count(*) FROM public.reservation WHERE id_business = 901 AND id_booking = 5000), 1::bigint, 'J04 one bill for the booking');

-- J03: seat a booking with a deposit bill at a table that is taken or switched off (without a deposit bill, arriving only
-- marks the booking; the table is checked when its bill is opened, one open bill per table)
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.mark_booking_arrived(5000, 5000)', 'PLACE_TAKEN', 'J03 seat booking 5000 at table 5000, which has an open bill');
SELECT (atk.val(atk.owner(901), $$SELECT public.create_place(gen_random_uuid(), 31)$$) ->> 'id') AS p31,
       (atk.val(atk.owner(901), $$SELECT public.create_place(gen_random_uuid(), 32)$$) ->> 'id') AS p32 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_place(%s, 31, NULL, 'not_available', false)$$, :p31), 'J03 setup: table 31 switched off');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.mark_booking_arrived(5000, %s)', :p31), 'PLACE_UNAVAILABLE', 'J03 seat a booking at a switched-off table');

-- J02: a booking with its deposit bill open is not cancelled; a booking ends once
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.cancel_booking(5000, 'cancelled')$$, 'BOOKING_BILL_OPEN', 'J02 cancel a booking whose deposit bill is open');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.mark_booking_arrived(5000, %s)', :p32), 'J02 allowed: the guests arrive at table 32');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.mark_booking_arrived(5000, %s)', :p32), 'BOOKING_NOT_PENDING', 'J02 they arrive twice');
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.cancel_booking(5000, 'no_show')$$, 'BOOKING_BILL_OPEN', 'J02 no-show after they arrived (its bill is open: refused first)');
SELECT ok(atk.run(atk.staff(901, 5001), $$SELECT public.cancel_booking(5000, 'arrived')$$) <> 'ok', 'J02 cancel_booking cannot set arrived');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.update_booking(5000, %s, now() + interval '5 days', 2, 'Sara', NULL, NULL, NULL)$$, :p32),
  'BOOKING_NOT_PENDING', 'J02 move a booking that already arrived');

-- L01: even the functions' owner cannot hard-delete history
SELECT is(atk.run('{"role":"fasolya_api"}', x), c, 'L01 the function owner: ' || x) FROM (VALUES
  ('DELETE FROM public.reservation WHERE id_business = 901', '42501'),
  ('DELETE FROM public.reservation_transaction WHERE id_business = 901', '42501'),
  ('DELETE FROM public.product WHERE id_business = 901', '42501'),
  ('DELETE FROM public.customer', '42501'),
  ('DELETE FROM public.product_finish WHERE id_business = 901 AND id = 5001', 'BATCH_HAS_MOVEMENTS'),
  ('DELETE FROM public.currency WHERE id_business = 901 AND id = 5000', 'BASE_CURRENCY_DELETE')) v(x, c);

-- L02: removing what bills point to keeps the history
SELECT atk.allowed(atk.owner(901), format('SELECT public.cancel_order_line(%s, true)', o.id), 'setup: the cola taken off open bill ' || o.id_reservation || ' (PRODUCT_ON_OPEN_BILL)')
  FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
 WHERE o.id_business = 901 AND o.id_product = 5000 AND o.parent_order_id IS NULL AND NOT o.is_deleted AND NOT r.is_discharged;
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_write_off(gen_random_uuid(), %s, %s)$$, id, item_left), 'L02 setup: the cola left is written off (PRODUCT_HAS_STOCK)')
  FROM public.product_finish WHERE id_business = 901 AND id_product = 5000 AND item_left > 0;
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_product(5000, 5000, '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'piece', false, false, true)$$, 'L02 remove the cola');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 901 AND id_product = 5000), 2::bigint, 'L02 its two bill lines are still there');
SELECT ok((SELECT is_deleted FROM public.product WHERE id_business = 901 AND id = 5000), 'L02 the product row is kept, marked removed');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5000, 1, 5001, 'cash')$$, 'L02 setup: a dollar payment');
SELECT atk.refused(atk.owner(901), 'SELECT public.delete_currency(5001)', 'CURRENCY_IN_USE', 'L02 delete a currency money was paid in');
SELECT atk.refused(atk.owner(901), 'SELECT public.delete_currency(5000)', 'BASE_CURRENCY_DELETE',
  'L02 delete the base currency: refused with its own reason, never "in use" (0194; the trigger refuses it too: L01)');
SELECT (atk.val(atk.owner(902), $$SELECT public.add_currency('EUR', 'E')$$) ->> 'id') AS eur \gset
SELECT atk.allowed(atk.owner(902), format('SELECT public.delete_currency(%s)', :eur), 'L02 allowed: delete a currency nothing used');

-- L03: a customer with an order in progress cannot delete the account
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$, 'L03 setup: c5 orders');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) LIMIT 1)), 'L03 setup: staff approve it');
SELECT atk.refused(atk.cust(atk.c(5)), 'SELECT public.delete_customer_account()', 'ORDER_ACTIVE', 'L03 c5 deletes the account while the food is being made');

-- L04: after deletion, the person is gone and the money is kept
SELECT atk.allowed(atk.cust(atk.c(2)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/c2', 'k', 'a', 'en', 'customer')$$, 'L04 setup: c2 has a push subscription');
SELECT atk.allowed(atk.cust(atk.c(2)), 'SELECT public.create_gift_wish(901, 5001)', 'L04 setup: c2 wishes for a dish');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.gift_wish(901, %s)', (SELECT max(id) FROM public.reservation_order_pending WHERE id_customer = atk.c(2))),
  'L04 setup: c1 gifts it (staff have not approved yet)');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.delete_customer_account()') ->> 'delete_login', 'true',
  'L04 allowed: c2 (seated, no app order) deletes the account, and the cloud API is told to delete the login too');
SELECT is((SELECT string_agg(status || '/' || (id_customer_gifter IS NULL), ',') FROM public.reservation_order_pending WHERE id_customer = atk.c(2)),
  'expired/true', 'L04 the deleted customer''s gifted wish expired and no longer names a gifter (nothing is served or charged)');
SELECT is((SELECT ROW(name, email, nickname)::text FROM public.customer WHERE id = atk.c(2)), '(,,)', 'L04 name, email and nickname are erased');
SELECT is((SELECT count(*) FROM public.customer_contact WHERE id_customer = atk.c(2)) + (SELECT count(*) FROM public.customer_location WHERE id_customer = atk.c(2))
        + (SELECT count(*) FROM public.customer_push_subscription WHERE id_customer = atk.c(2)), 0::bigint, 'L04 phones, addresses and push rows are gone');
SELECT is((SELECT count(*) FROM public.join_table WHERE id_customer = atk.c(2) AND NOT is_discharged), 0::bigint, 'L04 c2 left the table');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5001), 1::bigint, 'L04 the bill and its line stay');
SELECT atk.refused(atk.cust(atk.c(2)), $$SELECT public.add_contact('07700000002')$$, 'CUSTOMER_INACTIVE', 'L04 the deleted login adds a phone');
SELECT atk.refused(atk.cust(atk.c(2)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/c2b', 'k', 'a', 'en', 'customer')$$, 'CUSTOMER_INACTIVE',
  'L04 the deleted login saves a push subscription');

-- L06: a closed business keeps its data, refuses every write, and its link name stays taken
SELECT (SELECT count(*) FROM public.reservation WHERE id_business = 903) AS bills903 \gset
SELECT atk.allowed(atk.owner_email(903), 'SELECT public.close_business()', 'L06 allowed: the retailer closes');
SELECT is((SELECT count(*) FROM public.reservation WHERE id_business = 903), :bills903::bigint, 'L06 its bills are kept');
SELECT atk.refused(atk.staff(903, 5003), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":1}]'')', 'BUSINESS_CLOSED', 'L06 a sale after closing');
SELECT atk.refused(atk.owner_email(903), 'SELECT public.close_business()', 'BUSINESS_CLOSED', 'L06 close it twice');
-- L08 (0058, CLOSED BUSINESS RULE): a closed business is read by nobody, also with a login issued before it closed
SELECT is(atk.q(atk.staff(903, 5003), 'SELECT count(*) FROM public.reservation'), '0', 'L08 a staff login of the closed shop reads no bill');
SELECT is(atk.q(atk.staff(903, 5003), 'SELECT count(*) FROM public.business_customer'), '0', 'L08 ... no customer');
SELECT is(atk.q(atk.staff(903, 5003), 'SELECT count(*) FROM public.invoice'), '0', 'L08 ... no supplier invoice');
SELECT is(atk.q(atk.owner(903), 'SELECT count(*) FROM public.reservation'), '0', 'L08 the owner''s old login reads no bill either');
SELECT is(atk.q(atk.owner(903), 'SELECT count(*) FROM public.staff'), '0', 'L08 ... and no staff row');
SELECT ok(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.reservation')::int > 0, 'L08 allowed: another business still reads its bills');
SELECT ok((SELECT bool_and(prosrc ~ 'closed_at IS NULL') FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND proname IN ('fn_rls_staff_business', 'fn_rls_staff_business_with', 'fn_rls_server_business')),
  'L08 GUARD the read checks still hide a closed business');
SELECT ok(atk.run(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 903, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$) <> 'ok',
  'L06 an app order to a closed business');
INSERT INTO auth.users (id, email, email_confirmed_at) VALUES (atk.c(6), 'c6@atk.test', now()) ON CONFLICT DO NOTHING;
SELECT set_config('request.headers', '{"origin":"https://retailer.fasolya.com"}', true);
SELECT atk.refused(atk.cust(atk.c(6)), $$SELECT public.register_business('Shop', 'atk-shop', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'SLUG_TAKEN', 'L06 a new business takes the closed one''s link');

-- M03: after everything above, every stored total still equals its true count (the nightly check finds nothing)
-- L07 (owner, 2026-11-22, CUSTOMER ACCOUNT DELETION RULE point 4): a debt customer linked from the app keeps the
-- account's name at the business after the account is deleted, so the business always knows who owes it money.
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5001,"quantity":1}]')$$, 'L07 setup: add a 15,000 dish to bill 5000');
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 13690)', atk.ctx('join_c1'))) ->> 'id')::bigint AS req_c1 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :req_c1), 'L07 setup: c1 confirms the debt');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_debt_request => %s)$$, :req_c1), 'L07 setup: bill 5000 closes on c1');
SELECT id AS bc_c1 FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1) AND NOT is_deleted \gset
SELECT is((SELECT name FROM public.business_customer WHERE id_business = 901 AND id = :bc_c1), 'Customer c1', 'L07 confirming a debt copies the account''s name');
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.delete_customer_account()', 'L07 allowed: the customer deletes the account');
SELECT is((SELECT name || '/' || id_customer::text || '/' || is_deleted FROM public.business_customer WHERE id_business = 901 AND id = :bc_c1),
  'Customer c1/' || atk.c(1)::text || '/false', 'L07 the business still knows who it was (name, link, row kept)');
SELECT is((SELECT name FROM public.customer WHERE id = atk.c(1)), NULL, 'L07 the account itself is erased');

-- L10 (0079, 0080, ONE LOGIN TWO APPS RULE): one email login opens both apps; the app decides the role. Example:
-- Omar owns the restaurant 901 and orders at another place with the same login in the customer app.
SELECT atk.owner_email(901) || '{"sub":"00000000-0000-4000-8000-0000000000e1"}' AS omar \gset
SELECT atk.allowed(:'omar', $$SELECT public.register_customer('Omar', 'omar')$$, 'L10 allowed: the owner''s email login creates its customer account');
SELECT is((SELECT email FROM public.customer WHERE id = '00000000-0000-4000-8000-0000000000e1'), (SELECT email FROM public.business WHERE id = 901),
  'L10 the customer account has the same email as the business');
SELECT atk.allowed(:'omar', $$SELECT public.add_contact('07700000077')$$, 'L10 allowed: and acts as a customer (adds a phone)');
SELECT atk.allowed(:'omar', $$SELECT public.set_my_theme('macbook-space-gray', 'dark')$$, 'L10 allowed: the same login still acts as the owner');
SELECT atk.refused(atk.owner(901), $$SELECT public.register_customer('Boss', NULL)$$, 'NO_PERMISSION', 'L10 the owner''s POS login (no email) is never a customer');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.add_contact('07700000078')$$, 'NO_PERMISSION', 'L10 a staff POS login is never a customer');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.register_customer('PC', NULL)$$, 'NO_PERMISSION',
  'L10 the shop PC is never a customer');
-- notifications go to the app that asked
SELECT atk.allowed(:'omar', $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/omar-c', 'k', 'a', 'en', 'customer')$$,
  'L10 allowed: the customer app turns push on');
SELECT atk.allowed(:'omar', $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/omar-s', 'k', 'a', 'en', 'staff')$$,
  'L10 allowed: the business app turns push on');
SELECT is((SELECT count(*) FROM public.customer_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/omar-c' AND id_customer = '00000000-0000-4000-8000-0000000000e1')
        + (SELECT count(*) FROM public.staff_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/omar-s' AND id_business = 901
             AND id_staff = (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin)), 2::bigint,
  'L10 each device is saved for the app it came from (customer alerts in the customer app, order alerts in the business app)');
SELECT atk.refused(atk.cust(atk.c(3)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/c3s', 'k', 'a', 'en', 'staff')$$, 'NO_PERMISSION',
  'L10 a customer asks for the business app''s alerts');
SELECT atk.refused(:'omar', $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/omar-x', 'k', 'a', 'en', 'admin')$$, 'INVALID_VALUE',
  'L10 an unknown app');
SELECT atk.refused(:'omar', $$SELECT public.remove_push_subscription('https://fcm.googleapis.com/fcm/send/omar-c', NULL)$$, 'INVALID_VALUE', 'L10 remove without saying the app');
SELECT is(atk.val(:'omar', $$SELECT public.remove_push_subscription('https://fcm.googleapis.com/fcm/send/omar-c', 'customer')$$) ->> 'removed', 'true',
  'L10 allowed: the customer app turns push off');
SELECT is((SELECT count(*) FROM public.staff_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/omar-s'), 1::bigint, 'L10 the business app''s push is untouched');
-- deleting the customer account keeps the login, because the business uses it too
SELECT is(atk.val(:'omar', 'SELECT public.delete_customer_account()') ->> 'delete_login', 'false',
  'L10 the owner deletes the customer account: the cloud API is told to keep the login');
SELECT ok((SELECT is_deleted AND email IS NULL FROM public.customer WHERE id = '00000000-0000-4000-8000-0000000000e1'), 'L10 the customer data is erased');
SELECT atk.allowed(:'omar', $$SELECT public.set_my_theme('macbook-light', 'light')$$, 'L10 allowed: the owner still works in the business app');
-- L11 (0081, 0082): the kept login opens a new, empty customer account; the old account's history never shows.
-- Example: Omar deleted his customer account in March, kept his bakery, and orders again in April.
SELECT atk.refused(:'omar', $$SELECT public.add_contact('07700000079')$$, 'CUSTOMER_INACTIVE', 'L11 the deleted customer account still does nothing');
SELECT atk.allowed(:'omar', $$SELECT public.register_customer('Omar A', 'omara')$$, 'L11 allowed: the same login opens a new customer account');
SELECT ok((SELECT NOT is_deleted AND deleted_at IS NULL AND name = 'Omar A' AND email = (SELECT email FROM public.business WHERE id = 901)
             AND created_at = now() FROM public.customer WHERE id = '00000000-0000-4000-8000-0000000000e1'), 'L11 the new account is open, with a new start time');
SELECT atk.allowed(:'omar', $$SELECT public.add_contact('07700000079')$$, 'L11 allowed: and acts as a customer again');
SELECT atk.allowed(:'omar', $$SELECT public.register_customer('Someone else', 'x')$$, 'L11 allowed: registering again changes nothing');
SELECT is((SELECT name FROM public.customer WHERE id = '00000000-0000-4000-8000-0000000000e1'), 'Omar A', 'L11 an open account is never overwritten');
-- c2 deleted the account in L04 (an old table join on bill 5001 and an expired wish); opened again, none of it shows.
-- Test setup: this file is one transaction (one now()), so the old account's rows are moved a day back, as if made in March
UPDATE public.join_table SET created_at = now() - interval '1 day' WHERE id_customer = atk.c(2);
UPDATE public.reservation_order_pending SET created_at = now() - interval '1 day', updated_at = now() - interval '1 day' WHERE id_customer = atk.c(2);
SELECT atk.allowed(atk.cust(atk.c(2)), $$SELECT public.register_customer('Sara again', 'saraa')$$, 'L11 allowed: c2 opens a new account');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT to_jsonb(count(*)) FROM public.join_table')::text
       || '/' || atk.val(atk.cust(atk.c(2)), 'SELECT to_jsonb(count(*)) FROM public.reservation_order_pending')::text, '0/0',
  'L11 the old account''s table joins and app orders are not read');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_orders()') -> 'waiting', '[]'::jsonb, 'L11 "my orders" starts empty');
SELECT atk.allowed(atk.cust(atk.c(2)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1}]', 'takeaway')$$,
  'L11 allowed: the new account orders');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_orders()') -> 'waiting'), 1, 'L11 and sees only that new order');
-- deliveries: c5's takeaway (L03) shows; if c5's account had started after it (as when opened again), it would not
SELECT is(atk.val(atk.cust(atk.c(5)), 'SELECT to_jsonb(count(*)) FROM public.customer_order_tracking')::text, '1', 'L11 setup: c5 reads its own delivery');
UPDATE public.customer SET created_at = now() + interval '1 minute' WHERE id = atk.c(5);   -- test setup: c5's account starts later
SELECT is(atk.val(atk.cust(atk.c(5)), 'SELECT to_jsonb(count(*)) FROM public.customer_order_tracking')::text
       || '/' || atk.val(atk.cust(atk.c(5)), 'SELECT to_jsonb(count(*)) FROM public.order_status')::text
       || '/' || jsonb_array_length(atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_orders()') -> 'tracking'), '0/0/0',
  'L11 a delivery from before the account started is not read (its steps neither, nor in "my orders")');
UPDATE public.customer SET created_at = now() - interval '1 day' WHERE id = atk.c(5);
-- guard: no granted function picks the role from the login any more (the app says it); only register_business still refuses an owner,
-- because one email owns at most one business
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
              AND p.prosrc LIKE '%? ''id_staff''%' AND p.proname NOT IN ('register_business')), NULL,
  'L10 guard: no granted function decides staff or customer from the login itself');

SELECT is(atk.drift(), '', 'M03 no cache differs from its rows after this file''s actions');

-- L12 CUSTOMER ACCOUNT DELETION RULE (0101, 0102): an order is finished only when its bill is closed too. Fails on the code
-- before, where Noor deleted her account right after her unpaid delivery was marked delivered and her phone and address
-- were erased while the bill still waited for 30,000. Noor is a new customer with no other order.
SELECT 'dddddddd-0000-4000-8000-0000000000a7'::uuid AS l12c \gset
SELECT atk.allowed(atk.cust(:'l12c'), $q$SELECT public.register_customer('Noor', 'noor')$q$, 'L12 setup: Noor signs up');
SELECT (atk.val(atk.cust(:'l12c'), $q$SELECT public.add_contact('07733333333')$q$) ->> 'id')::bigint AS l12ph \gset
SELECT (atk.val(atk.cust(:'l12c'), format($q$SELECT public.add_location(%s, 'Street 7', NULL)$q$, (SELECT id FROM public.city WHERE name_en = 'Erbil'))) ->> 'id')::bigint AS l12ad \gset
SELECT atk.val(atk.cust(:'l12c'), format($q$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product": 5001, "quantity": 2}]', 'delivery', %s, %s)$q$,
  :l12ph, :l12ad)) ->> 'order_group' AS l12g \gset
SELECT atk.val(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, '[]')$q$, :'l12g')) ->> 'id_reservation' AS l12b \gset
SELECT id AS l12t FROM public.customer_order_tracking WHERE id_business = 901 AND id_reservation = :l12b \gset
SELECT atk.allowed(atk.owner(901), format($q$SELECT public.set_order_status(%s, %L)$q$, :l12t, s), 'L12 setup: ' || s) FROM unnest(ARRAY['done','shipping','delivered']) s;
SELECT atk.refused(atk.cust(:'l12c'), 'SELECT public.delete_customer_account()', 'ORDER_ACTIVE',
  'L12 the account is not deleted while the delivered order''s bill is unpaid');
-- the erase itself skips an order whose bill is open (whatever list called it)
SELECT is(public.erase_customer_delivery_data(901, :'l12c') ->> 'erased', '0', 'L12 the erase keeps the phone and address while the bill is open');
SELECT is((SELECT delivery_phone FROM public.customer_order_tracking WHERE id_business = 901 AND id = :l12t), '07733333333', 'L12 ... the phone is still there');
SELECT atk.allowed(atk.owner(901), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 30000, 5000, 'cash')$q$, :l12b), 'L12 setup: Noor pays, the bill closes');
SELECT atk.allowed(atk.cust(:'l12c'), 'SELECT public.delete_customer_account()', 'L12 allowed: once the bill is closed the account is deleted');
SELECT is(public.erase_customer_delivery_data(901, :'l12c') ->> 'erased', '1', 'L12 allowed: then the record is erased');

SELECT * FROM finish();
ROLLBACK;
