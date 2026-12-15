-- sql_test/attack/09_privacy.sql — category N: who can see a person's data, and what a log or a list gives away.
-- c1, c2 seated at the restaurant 901; c3, c4 seated at the clinic 902. CUSTOMER CHAT RULE, BUSINESS ISOLATION RULE.
-- Storage, Realtime and Auth settings are checked outside this file (REPORT.md, outside-the-database list).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- N03: the people list and the wish list give a nickname and a table, never an id, a name, an email or a phone
SELECT is((SELECT array_agg(DISTINCT k ORDER BY k) FROM jsonb_array_elements(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)')) e,
            jsonb_object_keys(e) k), ARRAY['id_join_table', 'nickname', 'table_number'], 'N03 list_people_here gives only join id, nickname, table');
SELECT ok(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)')::text !~ '(c2@atk|Customer c2|07722|0000000000c2)',
  'N03 no email, name, phone or customer id of c2 in it');
SELECT atk.allowed(atk.cust(atk.c(2)), 'SELECT public.create_gift_wish(901, 5001)', 'N03 setup: c2 wishes for a dish');
SELECT ok(COALESCE(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_gift_wishes(901)')::text, '') !~ '(c2@atk|Customer c2|07722|0000000000c2)',
  'N03 the wish list shows no email, name, phone or customer id');

-- N04: people lists and chats are for restaurants only (CUSTOMER CHAT RULE, 0036)
SELECT atk.refused(atk.cust(atk.c(3)), 'SELECT public.list_people_here(902)', 'CHAT_UNAVAILABLE', 'N04 a clinic patient lists the other patients');
SELECT atk.refused(atk.cust(atk.c(3)), format('SELECT public.request_chat(902, %s)', atk.ctx('join_c4')), 'CHAT_UNAVAILABLE', 'N04 a clinic patient asks another to chat');
SELECT atk.refused(atk.cust(atk.c(3)), format('SELECT public.block_customer(902, %s, NULL)', atk.ctx('join_c4')), 'CHAT_UNAVAILABLE', 'N04 a clinic patient blocks another');
SELECT atk.refused(atk.cust(atk.c(3)), 'SELECT public.answer_chat(902, 1, true)', 'CHAT_UNAVAILABLE', 'N04 a clinic patient answers a chat');
SELECT atk.refused(atk.cust(atk.c(3)), $$SELECT public.send_chat_message(902, 1, 'hi')$$, 'CHAT_UNAVAILABLE', 'N04 a clinic patient sends a message');
SELECT ok(atk.run(atk.cust(atk.c(3)), 'SELECT public.create_gift_wish(902, 5001)') <> 'ok', 'N04 allowed check: gift wishes already refuse a clinic');

-- N05: money tables need a money permission (FINANCE READ RULE, 0038)
SELECT (atk.val(atk.owner(901), $$SELECT public.create_expenditure_type(gen_random_uuid(), 'Rent')$$) ->> 'id') AS rent \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), 5000, 5000), public.record_expenditure(gen_random_uuid(), %s, 1000, 5000, 'cash', NULL, 'landlord')$$, :rent),
  'N05 setup: one expense');
SELECT is(atk.q(atk.staff(901, 5001), format('SELECT count(*) FROM public.%I', t)), '0', 'N05 the waiter (take_orders only) reads ' || t)
  FROM unnest(ARRAY['business_summary', 'expenditure', 'invoice', 'business_supplier_summary']) t;
SELECT ok(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.business_summary')::int > 0, 'N05 allowed: staff with view_reports read the drawer');
SELECT ok(atk.q(atk.owner(901), 'SELECT count(*) FROM public.expenditure')::int > 0, 'N05 allowed: the owner reads the expenses');
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_staff_permission(5002, %s, true)', (SELECT id FROM public.access_list WHERE code = 'expenses')),
  'N05 setup: staff 5002 may record expenses (and nothing else)');
SELECT ok(atk.q(atk.staff(901, 5002), 'SELECT count(*) FROM public.expenditure')::int > 0, 'N05 allowed: with expenses, the expense list');
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT count(*) FROM public.business_summary'), '0', 'N05 with expenses only: still no drawer total');
SELECT atk.allowed(atk.staff(901, 5001), $$SELECT public.record_payment(gen_random_uuid(), 5000, 500, 5000, 'cash')$$, 'N05 setup: the waiter takes a payment');
SELECT is(atk.q(atk.staff(901, 5001), 'SELECT count(*) FROM public.reservation_transaction'), atk.q(atk.owner(901), 'SELECT count(*) FROM public.reservation_transaction'),
  'N05 the waiter still reads every bill payment (needed to close a bill)');

-- N06: no password or hash is written to the change history
SELECT atk.allowed(atk.owner(901), $$SELECT public.add_staff('cook', 'S3cret-pass')$$, 'N06 setup: a new member with a password');
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff((SELECT id FROM public.staff WHERE id_business = 901 AND username = 'cook'), 'cook', 'N3w-secret', NULL, NULL)$$,
  'N06 setup: the password is changed');
SELECT is((SELECT count(*) FROM public.log l WHERE l::text ~ '(S3cret-pass|N3w-secret|\$2[aby]\$)'), 0::bigint, 'N06 the log holds neither password nor any hash');
SELECT is((SELECT count(*) FROM public.system_error_log l WHERE l::text ~ '(S3cret-pass|N3w-secret|\$2[aby]\$)'), 0::bigint, 'N06 the error log neither');

-- N07: the developer's error log is unreadable by every login
SELECT is(atk.run(c, 'SELECT count(*) FROM public.system_error_log'), '42501', 'N07 ' || n || ' reads system_error_log')
  FROM (VALUES (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff with every permission'), (atk.cust(atk.c(1)), 'a customer'),
               (atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'the sync account'), (atk.anon(), 'anon')) v(c, n);

-- REALTIME RULE: exactly the live tables are published, and each has RLS on (Supabase sends a change only to
-- logins its read policies allow)
SELECT is((SELECT array_agg(tablename::text ORDER BY tablename) FROM pg_publication_tables WHERE pubname = 'supabase_realtime'),
  ARRAY['booking', 'business_sync', 'customer_block', 'customer_chat', 'customer_chat_message', 'customer_order_tracking', 'debt_confirmation', 'join_table', 'order_status',
        'place', 'reservation', 'reservation_order', 'reservation_order_pending', 'reservation_transaction'], 'O06 the live tables are published');
SELECT ok(bool_and(c.relrowsecurity), 'O06 every published table has RLS on')
  FROM pg_publication_tables t JOIN pg_class c ON c.relname = t.tablename AND c.relnamespace = 'public'::regnamespace WHERE t.pubname = 'supabase_realtime';

-- N01: what staff see of an app customer: only customers who were at their business, and never the phone list
SELECT is(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.customer_contact'), '0', 'N01 restaurant staff read no customer phone list');
SELECT is(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.customer_location'), '0', 'N01 restaurant staff read no customer address');
SELECT is(atk.q(atk.staff(902, 5003), format('SELECT count(*) FROM public.customer WHERE id = %L', atk.c(1))), '0', 'N01 clinic staff do not see the restaurant''s customer');

SELECT atk.allowed(atk.owner(901), $$SELECT public.create_booking(gen_random_uuid(), 5000, now() + interval '3 days', 2, 'Omar', NULL)$$, 'N02 setup: a booking of 901 only');
-- N02: a refusal says nothing about the other business's row (same code and message as a missing id)
SELECT is(atk.run(atk.staff(902, 5003), 'SELECT public.cancel_booking(999999, ''cancelled'')'),
          atk.run(atk.staff(902, 5003), format('SELECT public.cancel_booking(%s, ''cancelled'')',
            (SELECT max(id) FROM public.booking WHERE id_business = 901 AND id NOT IN (SELECT id FROM public.booking WHERE id_business = 902)))),
  'N02 another business''s booking answers like a missing one');

-- N09 (0051, BOOKING READ RULE): bookings need take_orders. Every business has booking 5000; 902 is the clinic.
SELECT is(atk.q(atk.staff(902, 5002), 'SELECT count(*) FROM public.booking'), '0', 'N09 the clinic''s login with no permission reads no booking');
SELECT is(atk.q(atk.staff(902, 5002), 'SELECT count(*) FROM public.booking WHERE note IS NOT NULL OR booker_phone IS NOT NULL'), '0',
  'N09 ... not even names, phones or notes');
SELECT is(atk.q(atk.staff(902, 5001), 'SELECT count(*) FROM public.booking'), '1', 'N09 allowed: the clinic''s take_orders login reads its booking');
SELECT is(atk.q(atk.staff(902, 5001), 'SELECT count(*) FROM public.booking WHERE id_business <> 902'), '0', 'N09 ... and only its own business''s');
SELECT is(atk.q(atk.owner(902), 'SELECT count(*) FROM public.booking'), '1', 'N09 allowed: the owner reads the bookings');
SELECT is(atk.q(atk.staff(902, 5004), 'SELECT count(*) FROM public.booking'), '0', 'N09 a suspended login reads no booking');
-- GUARD: the tables EVERY active staff member may read, whatever their permissions. A table added to this list, or a
-- policy opened to everyone (booking, the money tables), fails here, so it is always the owner's decision.
-- business_location (0117): the business's own address, which every customer sees on its page anyway.
-- business_search_listing (0290): whether the owner lets search engines show the business, public by its nature.
SELECT is((SELECT string_agg(tablename, ', ' ORDER BY tablename) FROM pg_policies
            WHERE schemaname = 'public' AND roles @> '{authenticated}' AND qual ~ 'fn_rls_staff_business\(\)'),
  'access_permission, business, business_invoice_counter, business_location, business_search_listing, currency, customer, '
  'exchange_rate, exchange_rate_history, expenditure_type, join_table, log, menu, menu_printer, order_status, place, product, '
  'product_finish, product_finish_movement, product_img, product_price, product_price_history, reservation, '
  'reservation_discount, reservation_order, reservation_transaction, shortcut_order, staff, '
  'staff_push_subscription, supplier',
  'N09 GUARD the tables every staff member reads are exactly this list (booking is not on it)');
SELECT ok((SELECT qual ~ 'take_orders' FROM pg_policies WHERE schemaname = 'public' AND tablename = 'booking' AND policyname = 'booking_staff_read'),
  'N09 GUARD the booking policy still needs take_orders');

-- N10 (0052, 0053, DELIVERY READ RULE): delivery phones and addresses need online_orders. c5 sends two delivery orders
-- to 901 with the saved phone 5000 and address 5000; the owner approves one, so both tables hold a phone and an address.
SELECT (atk.val(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'delivery', 5000, 5000)$$)
  ->> 'order_group') AS dgrp1 \gset
SELECT (atk.val(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'delivery', 5000, 5000)$$)
  ->> 'order_group') AS dgrp2 \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.approve_online_order_cloud(%L)', :'dgrp1'), 'N10 setup: the owner approves one delivery');
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT count(*) FROM public.customer_order_tracking'), '0', 'N10 a login with no permission reads no delivery record');
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT count(*) FROM public.reservation_order_pending'), '0', 'N10 ... and no waiting app order');
SELECT is(atk.q(atk.staff(901, 5001), 'SELECT count(*) FROM public.customer_order_tracking'), '0', 'N10 the waiter (take_orders, not online_orders) reads none');
SELECT ok(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.customer_order_tracking WHERE delivery_address IS NOT NULL')::int >= 1,
  'N10 allowed: a login with online_orders reads the delivery address');
SELECT ok(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.reservation_order_pending WHERE delivery_phone IS NOT NULL')::int >= 1,
  'N10 allowed: ... and the waiting order''s phone');
SELECT is(atk.q(atk.staff(902, 5003), 'SELECT count(*) FROM public.customer_order_tracking WHERE id_business = 901'), '0', 'N10 another business reads none of them');
SELECT ok(atk.q(atk.owner(901), 'SELECT count(*) FROM public.customer_order_tracking')::int >= 1, 'N10 allowed: the owner reads them');
SELECT ok(atk.q(atk.cust(atk.c(5)), 'SELECT count(*) FROM public.customer_order_tracking')::int >= 1, 'N10 allowed: the customer reads their own order');
SELECT ok((SELECT bool_and(qual ~ 'online_orders') FROM pg_policies WHERE schemaname = 'public'
            AND policyname IN ('customer_order_tracking_staff_read', 'reservation_order_pending_staff_read')),
  'N10 GUARD both delivery policies still need online_orders');

-- N11 (0054, CUSTOMER NAME READ RULE): no login reads a customer's name or email; staff see the nickname. c1 sits at 901.
SELECT is(atk.run(atk.staff(901, 5003), 'SELECT name FROM public.customer'), '42501', 'N11 staff read customers'' names');
SELECT is(atk.run(atk.staff(901, 5003), 'SELECT email FROM public.customer'), '42501', 'N11 staff read customers'' emails');
SELECT is(atk.run(atk.owner(901), 'SELECT email FROM public.customer'), '42501', 'N11 the owner reads customers'' emails');
SELECT is(atk.run(atk.staff(901, 5003), 'SELECT * FROM public.customer'), '42501', 'N11 select=* on customer includes name and email: refused');
SELECT is(atk.q(atk.staff(901, 5003), format('SELECT nickname FROM public.customer WHERE id = %L', atk.c(1))), 'nick_c1', 'N11 allowed: staff read the nickname');
SELECT is(atk.run(atk.cust(atk.c(1)), 'SELECT email FROM public.customer'), '42501', 'N11 even the customer reads it only through the function');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_profile()') ->> 'email', 'c1@atk.test', 'N11 allowed: the customer reads their own email');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_profile()') ->> 'id', atk.c(1)::text, 'N11 ... their own row, never another''s');
SELECT is(atk.run(atk.staff(901, 5003), 'SELECT public.get_my_profile()'), 'NO_PERMISSION', 'N11 staff call the customer''s profile function');
-- GUARD: logins read exactly these customer columns; a new column, or name/email granted again, fails here
SELECT is((SELECT string_agg(attname, ', ' ORDER BY attname) FROM pg_attribute
            WHERE attrelid = 'public.customer'::regclass AND attnum > 0 AND NOT attisdropped
              AND has_column_privilege('authenticated', 'public.customer', attname, 'SELECT')),
  'color_mode, created_at, deleted_at, id, is_deleted, nickname', 'N11 GUARD logins read only these customer columns');

-- N12 (0055, DEBT CUSTOMER READ RULE): the customer list needs take_payment, manage_customers or corrections.
-- Every business has customer 5000 'Ahmed'. 5002 has no permission; 5001 holds take_payment.
SELECT is(atk.q(atk.staff(903, 5002), 'SELECT count(*) FROM public.business_customer'), '0', 'N12 a login with no permission reads no customer');
SELECT is(atk.q(atk.staff(903, 5002), 'SELECT count(*) FROM public.business_customer WHERE phone_number IS NOT NULL OR debt > 0'), '0',
  'N12 ... no phone, no debt');
SELECT is(atk.q(atk.staff(903, 5001), 'SELECT count(*) FROM public.business_customer WHERE id = 5000'), '1', 'N12 allowed: the cashier (take_payment) reads it');
SELECT is(atk.q(atk.staff(903, 5001), 'SELECT count(*) FROM public.business_customer WHERE id_business <> 903'), '0', 'N12 ... only its own business''s');
SELECT atk.allowed(atk.owner(903), $$SELECT public.set_staff_permission(5002, (SELECT id FROM public.access_list WHERE code = 'manage_customers'), true)$$,
  'N12 setup: give 5002 manage_customers');
SELECT is(atk.q(atk.staff(903, 5002), 'SELECT count(*) FROM public.business_customer WHERE id = 5000'), '1', 'N12 allowed: manage_customers reads it');
SELECT atk.allowed(atk.owner(903), $$SELECT public.set_staff_permission(5002, (SELECT id FROM public.access_list WHERE code = 'manage_customers'), false),
  public.set_staff_permission(5002, (SELECT id FROM public.access_list WHERE code = 'corrections'), true)$$, 'N12 setup: swap it for corrections');
SELECT is(atk.q(atk.staff(903, 5002), 'SELECT count(*) FROM public.business_customer WHERE id = 5000'), '1', 'N12 allowed: corrections reads it');
SELECT is(atk.q(atk.owner(903), 'SELECT count(*) FROM public.business_customer WHERE id = 5000'), '1', 'N12 allowed: the owner reads it');
SELECT ok((SELECT qual ~ 'take_payment' AND qual ~ 'manage_customers' AND qual ~ 'corrections' FROM pg_policies
            WHERE schemaname = 'public' AND policyname = 'business_customer_staff_read'), 'N12 GUARD the customer list still needs one of the three permissions');

-- N13 (0097, LOG READ RULE): the change history. The owner and view_reports read every row; anyone else only the rows of
-- their own actions. Fails on the code before 0097, where the no-permission login read the drawer, expense and debt rows.
SELECT atk.allowed(atk.owner(903), $$SELECT public.record_add_take_money(gen_random_uuid(), 500000, 5000, false, 'float')$$, 'N13 setup: the owner puts cash in');
SELECT atk.allowed(atk.owner(903), $$SELECT public.update_business_customer(5000, 'Ahmed Karim', NULL, 'owes for the wedding', NULL, NULL)$$,
  'N13 setup: the owner notes a customer');
SELECT atk.allowed(atk.staff(903, 5001), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5001,"quantity":1}]'')', 'N13 setup: the waiter adds a dish');
SELECT is(atk.q(atk.staff(903, 5002), $$SELECT count(*) FROM public.log WHERE table_name IN ('add_take_money', 'business_customer')$$), '0',
  'N13 a login with no permission reads no drawer or customer row in the history');
SELECT is(atk.q(atk.staff(903, 5001), 'SELECT count(*) FROM public.log WHERE id_staff IS DISTINCT FROM 5001'), '0',
  'N13 the waiter reads nobody else''s rows, and no system row');
SELECT ok(atk.q(atk.staff(903, 5001), 'SELECT count(*) FROM public.log WHERE id_staff = 5001')::int > 0, 'N13 allowed: the waiter reads their own actions');
SELECT ok(atk.q(atk.staff(903, 5003), $$SELECT count(*) FROM public.log WHERE table_name = 'add_take_money'$$)::int > 0,
  'N13 allowed: view_reports reads everyone''s rows');
SELECT ok(atk.q(atk.owner(903), 'SELECT count(*) FROM public.log WHERE id_staff = 5001')::int > 0, 'N13 allowed: the owner reads the waiter''s rows');
SELECT is(atk.q(atk.staff(903, 5001), 'SELECT count(*) FROM public.log WHERE id_business <> 903'), '0', 'N13 ... only its own business''s');
SELECT is(atk.q(atk.staff(903, 5004), 'SELECT count(*) FROM public.log'), '0', 'N13 a suspended login reads no history, not even its own');
SELECT ok((SELECT qual ~ 'view_reports' AND qual ~ 'id_staff' FROM pg_policies WHERE schemaname = 'public' AND policyname = 'log_staff_read'),
  'N13 GUARD the history policy still needs view_reports, or the login''s own id_staff');

-- N14 (0104, COST READ RULE): costs and profit need a money permission, like the invoices they come from. Batches 5000
-- (7 cola at 750) and 5001 (3 at 800) and dish 5001's cost 5,000 come from _setup; the open bills hold one cola each.
SELECT is(atk.run(atk.staff(901, w), format('SELECT %s FROM public.%I', c, t)), '42501', 'N14 ' || n || ' reads ' || t || '.' || c)
  FROM (VALUES (5001, 'the waiter'), (5002, 'a login with no permission'), (5003, 'even staff with every permission')) l(w, n),
       (VALUES ('product_finish', 'cost'), ('product_finish', 'cost_base'), ('product_finish', 'total_cost'),
               ('reservation_order', 'price_buy'), ('reservation', 'profit'), ('reservation', 'final_profit')) v(t, c);
SELECT is(atk.run(atk.owner(901), 'SELECT total_cost FROM public.product_finish'), '42501', 'N14 not even the owner reads them from the table');
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT count(*) FROM public.product_prep'), '0', 'N14 a login with no permission reads no prepared dish cost');
SELECT is(atk.q(atk.staff(901, 5001), 'SELECT count(*) FROM public.product_prep'), '0', 'N14 ... nor the waiter');
SELECT is(atk.q(atk.owner(901), 'SELECT count(*) FROM public.product_prep'), '1', 'N14 allowed: the owner reads the dish cost');
SELECT is(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.product_prep'), '1', 'N14 allowed: view_reports / manage_menu read it');
-- the rest of each row stays readable, so the stock, order and bill screens work as before
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT sum(item_left) FROM public.product_finish WHERE id IN (5000, 5001)'), atk.q(atk.owner(901), 'SELECT sum(item_left) FROM public.product_finish WHERE id IN (5000, 5001)'),
  'N14 allowed: every staff member still reads how much stock is left');
SELECT is(atk.q(atk.staff(901, 5001), 'SELECT count(price_sell) FROM public.reservation_order WHERE id_reservation = 5000'), '1', 'N14 allowed: the waiter reads the line and its price');
SELECT is(atk.q(atk.staff(901, 5001), 'SELECT final_total FROM public.reservation WHERE id = 5000'), '1500.000', 'N14 allowed: the waiter reads the bill''s total');
-- read_costs: who may ask
SELECT atk.refused(atk.staff(901, w), format('SELECT public.read_costs(%L, ARRAY[5000])', k), 'NO_PERMISSION', 'N14 ' || n || ' asks read_costs for ' || k)
  FROM (VALUES (5001, 'the waiter'), (5002, 'a login with no permission')) l(w, n), unnest(ARRAY['batch', 'line', 'bill']) k;
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.read_costs('batch', ARRAY[5000])$$, 'STAFF_INACTIVE', 'N14 a suspended login asks read_costs');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.read_costs('bill', ARRAY[5000])$$, 'NO_PERMISSION', 'N14 a customer asks read_costs');
SELECT is(atk.val(atk.owner(901), $$SELECT public.read_costs('batch', ARRAY[5000, 5001])$$) -> 0 ->> 'cost', '750.000000', 'N14 allowed: the owner reads batch 5000''s cost');
SELECT is(jsonb_array_length(atk.val(atk.owner(901), $$SELECT public.read_costs('batch', ARRAY[5000, 5001])$$)), 2, 'N14 ... and both batches');
SELECT is(jsonb_array_length(atk.val(atk.staff(901, 5003), $$SELECT public.read_costs('line', ARRAY(SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000))$$)), 1,
  'N14 allowed: view_reports reads the cost of a bill''s line');
SELECT ok(atk.val(atk.staff(901, 5003), $$SELECT public.read_costs('bill', ARRAY[5000])$$) -> 0 ? 'final_profit', 'N14 allowed: view_reports reads a bill''s profit');
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_staff_permission(5002, %s, true)', (SELECT id FROM public.access_list WHERE code = 'receive_stock')),
  'N14 setup: staff 5002 may also receive stock');
SELECT is(jsonb_array_length(atk.val(atk.staff(901, 5002), $$SELECT public.read_costs('batch', ARRAY[5000])$$)), 1, 'N14 allowed: receive_stock reads a batch''s cost');
SELECT atk.refused(atk.staff(901, 5002), $$SELECT public.read_costs('bill', ARRAY[5000])$$, 'NO_PERMISSION', 'N14 ... but not a bill''s profit');
-- another business's ids give nothing; bad inputs are refused
SELECT (atk.val(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 4, 4000, 'production', NULL, NULL)$$) ->> 'id_product_finish') AS b902 \gset
SELECT is(atk.val(atk.owner(901), format('SELECT public.read_costs(%L, ARRAY[%s])', 'batch', :b902)), '[]'::jsonb, 'N14 the owner of 901 asks for a batch only 902 has: nothing');
SELECT atk.refused(atk.owner(901), format('SELECT public.read_costs(%s, %s)', k, ids), 'INVALID_VALUE', 'N14 read_costs(' || k || ', ' || ids || ')')
  FROM (VALUES ($$'invoice'$$, 'ARRAY[5000]'), ('NULL', 'ARRAY[5000]'), ($$'batch'$$, 'NULL'), ($$'batch'$$, $$'{}'::bigint[]$$),
               ($$'batch'$$, 'ARRAY(SELECT generate_series(1, 1001))::bigint[]')) v(k, ids);
-- N15 list_stock (TABLE READ RULE, 0124): every staff member lists the stock, but only those read_costs answers see or
-- sort by cost and value; the order alone would tell which product costs most
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.list_stock(%L, %L, %L, %s, %L, 0)', 'all', '', s, d, 'en'), 'NO_PERMISSION',
  'N15 the waiter sorts the stock by ' || s) FROM unnest(ARRAY['cost', 'value']) s, unnest(ARRAY['true', 'false']) d;
SELECT is(atk.val(atk.staff(901, 5001), $$SELECT public.list_stock('all', '', 'name', false, 'en', 0)$$) ->> 'costs_seen', 'false', 'N15 allowed: the waiter lists the stock, without costs');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_stock('all', '', 'left', true, 'en', 0)$$) -> 'rows') r
  WHERE r ->> 'value' IS NOT NULL OR r ->> 'cost_each' IS NOT NULL), 0::bigint, 'N15 ... and no row carries a cost or a value');
SELECT is(atk.val(atk.staff(901, 5001), $$SELECT public.list_stock('all', '', 'name', false, 'en', 0)$$) ->> 'value', NULL, 'N15 ... nor the footer');
SELECT is(atk.val(atk.staff(901, 5002), $$SELECT public.list_stock('all', '', 'value', true, 'en', 0)$$) ->> 'costs_seen', 'true', 'N15 allowed: receive_stock sorts by value');
SELECT is(atk.val(atk.staff(901, 5003), $$SELECT public.list_stock('all', '', 'cost', false, 'ar', 0)$$) ->> 'costs_seen', 'true', 'N15 allowed: view_reports sorts by cost');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_stock('all', '', 'name', false, 'en', 0)$$, 'STAFF_INACTIVE', 'N15 a suspended login lists the stock');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_stock('all', '', 'name', false, 'en', 0)$$, 'NO_PERMISSION', 'N15 a customer lists the stock');
-- the same ids in two businesses: 901 sees only its own products and batches (902 now has a batch of its product 5000)
SELECT is((atk.val(atk.owner(901), $$SELECT public.list_stock('all', '', 'name', false, 'en', 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.product WHERE id_business = 901 AND NOT is_prepared AND NOT is_deleted), 'N15 901 counts only its own products');
SELECT is((atk.val(atk.owner(901), $$SELECT public.list_stock('all', '', 'name', false, 'en', 0)$$) ->> 'batches')::bigint,
  (SELECT count(*) FROM public.product_finish f JOIN public.product p ON p.id_business = f.id_business AND p.id = f.id_product
    WHERE f.id_business = 901 AND f.item_left > 0 AND NOT p.is_prepared AND NOT p.is_deleted), 'N15 ... and only its own batches');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_stock(%s)', a), 'INVALID_VALUE', 'N15 list_stock(' || a || ')')
  FROM unnest(ARRAY[$$'some', '', 'name', false, 'en', 0$$, $$NULL, '', 'name', false, 'en', 0$$, $$'all', '', 'price', false, 'en', 0$$,
    $$'all', '', NULL, false, 'en', 0$$, $$'all', '', 'name', NULL, 'en', 0$$, $$'all', '', 'name', false, 'fr', 0$$,
    $$'all', '', 'name', false, NULL, 0$$, $$'all', '', 'name', false, 'en', -1$$, $$'all', '', 'name', false, 'en', 100001$$,
    $$'all', '', 'name', false, 'en', NULL$$, $$'all', repeat('x', 101), 'name', false, 'en', 0$$]) a;
-- N16 list_menu_products (TABLE READ RULE, 0129): every staff member lists the menu, but only those product_prep's read policy
-- lets in see or sort by the kitchen cost
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.list_menu_products(NULL, %L, %L, %s, %L, 0)', '', 'cost', d, 'en'), 'NO_PERMISSION',
  'N16 the waiter sorts the menu by kitchen cost') FROM unnest(ARRAY['true', 'false']) d;
SELECT is(atk.val(atk.staff(901, 5001), $$SELECT public.list_menu_products(NULL, '', 'price', true, 'en', 0)$$) ->> 'costs_seen', 'false', 'N16 allowed: the waiter lists the menu, without costs');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0)$$) -> 'rows') r
  WHERE r ->> 'cost' IS NOT NULL), 0::bigint, 'N16 ... and no row carries a kitchen cost');
SELECT is((SELECT r ->> 'cost' FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_menu_products(NULL, '', 'cost', true, 'en', 0)$$) -> 'rows') r
  WHERE (r ->> 'id')::bigint = 5001), '5000.000', 'N16 allowed: the owner sees the dish''s kitchen cost');
SELECT is(atk.val(atk.staff(901, 5003), $$SELECT public.list_menu_products(NULL, '', 'cost', false, 'ar', 0)$$) ->> 'costs_seen', 'true', 'N16 allowed: view_reports sorts by cost');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0)$$, 'STAFF_INACTIVE', 'N16 a suspended login lists the menu');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0)$$, 'NO_PERMISSION', 'N16 a customer lists the menu');
SELECT is((atk.val(atk.owner(901), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.product WHERE id_business = 901 AND NOT is_deleted), 'N16 901 counts only its own products');
SELECT atk.refused(atk.owner(901), 'SELECT public.list_menu_products(999999, '''', ''name'', false, ''en'', 0)', 'NOT_FOUND', 'N16 a section that does not exist');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_menu_products(%s)', a), 'INVALID_VALUE', 'N16 list_menu_products(' || a || ')')
  FROM unnest(ARRAY[$$NULL, '', 'colour', false, 'en', 0$$, $$NULL, '', NULL, false, 'en', 0$$, $$NULL, '', 'name', NULL, 'en', 0$$,
    $$NULL, '', 'name', false, 'fr', 0$$, $$NULL, '', 'name', false, 'en', -1$$, $$NULL, '', 'name', false, 'en', 100001$$,
    $$NULL, repeat('x', 101), 'name', false, 'en', 0$$]) a;
-- N17 list_customers (TABLE READ RULE, 0131): the customer list with its debts, read only by those the read policy lets in
-- (DEBT CUSTOMER READ RULE): 5001 has take_payment, 5002 nothing
SELECT atk.refused(atk.staff(901, 5002), $$SELECT public.list_customers('all', '', 'name', false, 0)$$, 'NO_PERMISSION', 'N17 a login with no permission reads the customers');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_customers('all', '', 'name', false, 0)$$, 'STAFF_INACTIVE', 'N17 a suspended login reads the customers');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_customers('all', '', 'name', false, 0)$$, 'NO_PERMISSION', 'N17 a customer reads the customer list');
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.list_customers('all', '', 'debt', true, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.business_customer WHERE id_business = 901 AND NOT is_deleted), 'N17 allowed: take_payment reads 901''s customers, and only 901''s');
SELECT is((atk.val(atk.owner(901), $$SELECT public.list_customers('all', '', 'name', false, 0)$$) ->> 'owed')::numeric,
  (SELECT COALESCE(sum(debt), 0) FROM public.business_customer WHERE id_business = 901 AND NOT is_deleted)::numeric, 'N17 what they owe together, 901''s only');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_customers(%s)', a), 'INVALID_VALUE', 'N17 list_customers(' || a || ')')
  FROM unnest(ARRAY[$$'some', '', 'name', false, 0$$, $$NULL, '', 'name', false, 0$$, $$'all', '', 'colour', false, 0$$, $$'all', '', NULL, false, 0$$,
    $$'all', '', 'name', NULL, 0$$, $$'all', '', 'name', false, -1$$, $$'all', '', 'name', false, 100001$$, $$'all', repeat('x', 101), 'name', false, 0$$]) a;
-- N18 list_suppliers (TABLE READ RULE, 0132): every staff member lists the suppliers, but only the money permissions see or sort
-- by what is owed and the invoices (FINANCE READ RULE): the waiter 5001 has none (5002 was given receive_stock in N14), 5003 every one
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.list_suppliers(%L, %L, %s, 0)', '', s, 'true'), 'NO_PERMISSION',
  'N18 the waiter sorts the suppliers by ' || s) FROM unnest(ARRAY['due', 'invoices']) s;
SELECT is(atk.val(atk.staff(901, 5001), $$SELECT public.list_suppliers('', 'name', false, 0)$$) ->> 'money_seen', 'false', 'N18 allowed: the waiter lists the suppliers, without money');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_suppliers('', 'name', false, 0)$$) -> 'rows') r
  WHERE r ->> 'due' IS NOT NULL OR r ->> 'invoices' IS NOT NULL), 0::bigint, 'N18 ... and no row carries what is owed or the invoices');
SELECT is(atk.val(atk.staff(901, 5001), $$SELECT public.list_suppliers('', 'name', false, 0)$$) ->> 'due', NULL, 'N18 ... nor the footer');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.list_suppliers('', 'due', true, 0)$$) ->> 'due')::numeric,
  (SELECT COALESCE(sum(total_due_base), 0) FROM public.business_supplier_summary WHERE id_business = 901)::numeric, 'N18 allowed: a money permission sees what 901 owes, 901''s only');
SELECT is((atk.val(atk.owner(901), $$SELECT public.list_suppliers('', 'name', false, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.supplier WHERE id_business = 901 AND NOT is_deleted), 'N18 901 counts only its own suppliers');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_suppliers('', 'name', false, 0)$$, 'STAFF_INACTIVE', 'N18 a suspended login lists the suppliers');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_suppliers('', 'name', false, 0)$$, 'NO_PERMISSION', 'N18 a customer lists the suppliers');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_suppliers(%s)', a), 'INVALID_VALUE', 'N18 list_suppliers(' || a || ')')
  FROM unnest(ARRAY[$$'', 'colour', false, 0$$, $$'', NULL, false, 0$$, $$'', 'name', NULL, 0$$, $$'', 'name', false, -1$$,
    $$'', 'name', false, 100001$$, $$repeat('x', 101), 'name', false, 0$$]) a;
-- N19 list_expenses (TABLE READ RULE, 0133): only the owner, view_reports, expenses or cancel_expense read the expenses
-- (FINANCE READ RULE): the waiter 5001 has none, 5003 every one
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.list_expenses('date', true, 0)$$, 'NO_PERMISSION', 'N19 the waiter reads the expenses');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.list_expenses('amount', true, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.expenditure WHERE id_business = 901 AND id_reversed_transaction IS NULL), 'N19 allowed: expenses reads 901''s expenses, and only 901''s');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_expenses('date', true, 0)$$) -> 'rows') r
  WHERE NOT EXISTS (SELECT 1 FROM public.expenditure e WHERE e.id_business = 901 AND e.id = (r ->> 'id')::bigint AND e.id_reversed_transaction IS NULL)),
  0::bigint, 'N19 every row is one of 901''s own expenses, never a reversal row');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_expenses('date', true, 0)$$, 'STAFF_INACTIVE', 'N19 a suspended login reads the expenses');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_expenses('date', true, 0)$$, 'NO_PERMISSION', 'N19 a customer reads the expenses');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_expenses(%s)', a), 'INVALID_VALUE', 'N19 list_expenses(' || a || ')')
  FROM unnest(ARRAY[$$'colour', false, 0$$, $$NULL, false, 0$$, $$'date', NULL, 0$$, $$'date', false, -1$$, $$'date', false, 100001$$, $$'date', false, NULL$$]) a;
-- N20 list_logs (TABLE READ RULE, 0134): the owner and view_reports read every log row of their business, other staff
-- only their own actions (LOG READ RULE): the waiter 5001 has no view_reports, 5003 every permission
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.list_logs('30_days', NULL, 'when', true, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.log WHERE id_business = 901 AND id_staff = 5001
     AND created_at >= (date_trunc('day', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)) - interval '29 days')
                       AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)),
  'N20 the waiter reads only their own changes');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_logs('30_days', NULL, 'when', true, 0)$$) -> 'rows') r
  WHERE (r ->> 'id_staff') IS DISTINCT FROM '5001'), 0::bigint, 'N20 ... and no row of anyone else''s');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.list_logs('30_days', NULL, 'when', true, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.log WHERE id_business = 901
     AND created_at >= (date_trunc('day', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)) - interval '29 days')
                       AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)),
  'N20 allowed: view_reports reads every change of 901, and only 901''s');
SELECT atk.refused(atk.owner(901), $$SELECT public.list_logs('today', 999999, 'when', true, 0)$$, 'NOT_FOUND', 'N20 a person of another business');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_logs('today', NULL, 'when', true, 0)$$, 'STAFF_INACTIVE', 'N20 a suspended login reads the history');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_logs('today', NULL, 'when', true, 0)$$, 'NO_PERMISSION', 'N20 a customer reads the history');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_logs(%s)', a), 'INVALID_VALUE', 'N20 list_logs(' || a || ')')
  FROM unnest(ARRAY[$$'year', NULL, 'when', true, 0$$, $$NULL, NULL, 'when', true, 0$$, $$'today', NULL, 'colour', true, 0$$, $$'today', NULL, NULL, true, 0$$,
    $$'today', NULL, 'when', NULL, 0$$, $$'today', NULL, 'when', true, -1$$, $$'today', NULL, 'when', true, 100001$$]) a;
-- N21 list_month_ends (TABLE READ RULE, 0135): only the owner and view_reports read the month-ends (FINANCE READ RULE)
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.list_month_ends('month', true, 0)$$, 'NO_PERMISSION', 'N21 the waiter reads the month-ends');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.list_month_ends('cash', true, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.monthly_business_summary_snapshot WHERE id_business = 901), 'N21 allowed: view_reports reads 901''s month-ends, and only 901''s');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_month_ends('month', true, 0)$$, 'STAFF_INACTIVE', 'N21 a suspended login reads the month-ends');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_month_ends('month', true, 0)$$, 'NO_PERMISSION', 'N21 a customer reads the month-ends');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_month_ends(%s)', a), 'INVALID_VALUE', 'N21 list_month_ends(' || a || ')')
  FROM unnest(ARRAY[$$'colour', true, 0$$, $$NULL, true, 0$$, $$'month', NULL, 0$$, $$'month', true, -1$$, $$'month', true, 100001$$]) a;
-- N22 list_currencies (TABLE READ RULE, 0136): every staff member reads the business's own currencies and rates
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.list_currencies('code', false, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.currency WHERE id_business = 901), 'N22 allowed: the waiter reads 901''s currencies, and only 901''s');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_currencies('code', false, 0)$$) -> 'rows') r
  WHERE NOT EXISTS (SELECT 1 FROM public.currency c WHERE c.id_business = 901 AND c.id = (r ->> 'id')::bigint)), 0::bigint, 'N22 ... never another business''s');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_currencies('code', false, 0)$$, 'STAFF_INACTIVE', 'N22 a suspended login reads the currencies');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_currencies('code', false, 0)$$, 'NO_PERMISSION', 'N22 a customer reads the currencies');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_currencies(%s)', a), 'INVALID_VALUE', 'N22 list_currencies(' || a || ')')
  FROM unnest(ARRAY[$$'colour', true, 0$$, $$NULL, true, 0$$, $$'code', NULL, 0$$, $$'code', true, -1$$, $$'code', true, 100001$$]) a;
-- N23 list_printers (TABLE READ RULE, 0137): every staff member reads the business's own printers
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.list_printers('name', false, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.printer p WHERE p.id_business = 901), 'N23 allowed: the waiter reads 901''s printers, and only 901''s');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_printers('name', false, 0)$$) -> 'rows') r,
  jsonb_array_elements(r -> 'sections') x WHERE NOT EXISTS (SELECT 1 FROM public.menu_printer p WHERE p.id_business = 901 AND p.id = (x ->> 'id')::bigint)),
  0::bigint, 'N23 ... never another business''s');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_printers('name', false, 0)$$, 'STAFF_INACTIVE', 'N23 a suspended login reads the printers');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_printers('name', false, 0)$$, 'NO_PERMISSION', 'N23 a customer reads the printers');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_printers(%s)', a), 'INVALID_VALUE', 'N23 list_printers(' || a || ')')
  FROM unnest(ARRAY[$$'colour', true, 0$$, $$NULL, true, 0$$, $$'name', NULL, 0$$, $$'name', true, -1$$, $$'name', true, 100001$$]) a;
-- N24 list_bookings (TABLE READ RULE, 0138): every staff member reads the business's own bookings
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_bookings('later', 'when', false, 0)$$) -> 'rows') r
  WHERE NOT EXISTS (SELECT 1 FROM public.booking b WHERE b.id_business = 901 AND b.id = (r ->> 'id')::bigint)), 0::bigint, 'N24 allowed: the waiter reads only 901''s bookings');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_bookings('today', 'when', false, 0)$$, 'STAFF_INACTIVE', 'N24 a suspended login reads the bookings');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_bookings('today', 'when', false, 0)$$, 'NO_PERMISSION', 'N24 a customer reads the bookings');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_bookings(%s)', a), 'INVALID_VALUE', 'N24 list_bookings(' || a || ')')
  FROM unnest(ARRAY[$$'yesterday', 'when', false, 0$$, $$NULL, 'when', false, 0$$, $$'today', 'colour', false, 0$$, $$'today', 'when', NULL, 0$$,
    $$'today', 'when', false, -1$$, $$'today', 'when', false, 100001$$]) a;
-- N25 list_closed_bills (TABLE READ RULE, 0139): only corrections reads the closed bills to fix; 5001 has no corrections
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.list_closed_bills('30_days', NULL, 'closed', true, 0)$$, 'NO_PERMISSION', 'N25 the waiter lists closed bills');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.list_closed_bills('30_days', NULL, 'closed', true, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.reservation WHERE id_business = 901 AND is_discharged
     AND COALESCE(discharged_at, updated_at) >= (date_trunc('day', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)) - interval '29 days')
                                                AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)),
  'N25 allowed: corrections lists 901''s closed bills, and only 901''s');
-- 902 closes a takeaway of its own first, so the check never borrows a closed bill that happens to be on the database (on a
-- freshly wiped dev project there was none, and the query below broke). Its id is new, so 901 has no bill with that number.
SELECT (atk.val(atk.staff(902, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS n25_other \gset
SELECT atk.allowed(atk.staff(902, 5003), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5000,"quantity":1}]')$$, :n25_other),
  'N25 setup: 902 sells a cola on a takeaway');
SELECT atk.allowed(atk.staff(902, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 1500, 5000, 'cash')$$, :n25_other),
  'N25 setup: 902 closes it');
SELECT is((SELECT count(*) FROM public.reservation WHERE id_business = 901 AND id = :n25_other), 0::bigint, 'N25 setup: 901 has no bill with that number');
SELECT is((atk.val(atk.owner(902), format('SELECT public.list_closed_bills(%L, %s, %L, true, 0)', '30_days', :n25_other, 'closed')) ->> 'total')::bigint,
  1::bigint, 'N25 902 finds its own bill by that number, so the search really looks');
SELECT is((atk.val(atk.owner(901), format('SELECT public.list_closed_bills(%L, %s, %L, true, 0)', '30_days', :n25_other, 'closed')) ->> 'total')::bigint,
  0::bigint, 'N25 another business''s bill number finds nothing');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_closed_bills('today', NULL, 'closed', true, 0)$$, 'STAFF_INACTIVE', 'N25 a suspended login lists closed bills');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_closed_bills('today', NULL, 'closed', true, 0)$$, 'NO_PERMISSION', 'N25 a customer lists closed bills');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_closed_bills(%s)', a), 'INVALID_VALUE', 'N25 list_closed_bills(' || a || ')')
  FROM unnest(ARRAY[$$'year', NULL, 'closed', true, 0$$, $$NULL, NULL, 'closed', true, 0$$, $$'today', NULL, 'colour', true, 0$$, $$'today', NULL, NULL, true, 0$$,
    $$'today', NULL, 'closed', NULL, 0$$, $$'today', NULL, 'closed', true, -1$$, $$'today', NULL, 'closed', true, 100001$$]) a;
-- N26 report_period_sales (0205): the evening report's three numbers, counted here. Only view_reports. An empty bill is not a sale.
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.report_period_sales('-infinity')$$, 'NO_PERMISSION', 'N26 the waiter reads the sales');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.report_period_sales('-infinity')$$) ->> 'bills')::bigint,
  (SELECT count(*) FROM public.reservation WHERE id_business = 901 AND is_discharged AND total > 0),
  'N26 allowed: view_reports reads 901''s sales, and only 901''s');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.report_period_sales('-infinity')$$) ->> 'total')::numeric,
  (SELECT COALESCE(sum(final_total), 0) FROM public.reservation WHERE id_business = 901 AND is_discharged AND total > 0),
  'N26 ... the total is the sum of those bills');
SELECT is((atk.val(atk.owner(901), $$SELECT public.report_period_sales('infinity')$$) ->> 'bills')::bigint, 0::bigint,
  'N26 a period that has not started counts nothing');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.report_period_sales(now())$$, 'STAFF_INACTIVE', 'N26 a suspended login reads the sales');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.report_period_sales(now())$$, 'NO_PERMISSION', 'N26 a customer reads the sales');
SELECT atk.refused(atk.owner(901), $$SELECT public.report_period_sales(NULL)$$, 'INVALID_VALUE', 'N26 report_period_sales(NULL)');
-- GUARD: a column named like a cost or a profit that a login can read sits only on a table whose read policies all need
-- a money permission, so a new cost column cannot be left open to every staff member
SELECT is((SELECT string_agg(c.table_name || '.' || c.column_name, ', ' ORDER BY 1) FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.column_name ~ '(^|_)(cost|profit)(_|$)|^price_buy$'
              AND has_column_privilege('authenticated', ('public.' || c.table_name)::regclass, c.column_name, 'SELECT')
              AND EXISTS (SELECT 1 FROM pg_policies p WHERE p.schemaname = 'public' AND p.tablename = c.table_name
                             AND p.qual !~ 'fn_rls_staff_business_with')), NULL,
  'N14 GUARD every cost or profit column a login can read needs a money permission (COST READ RULE)');

-- N27 list_stock_outs (TABLE READ RULE, 0286): every staff member lists a product's stock outs (the movement table's own
-- read policy lets every staff member read it), and only their own business's: every business has product 5000, batch 5000
SELECT atk.allowed(atk.owner(902), $$SELECT public.record_damage(gen_random_uuid(), 5000, 1, 'only 902')$$, 'N27 setup: 902 breaks one cola of its batch 5000');
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_write_off(gen_random_uuid(), 5000, 1, 'only 901')$$, 'N27 setup: 901 writes off one cola of its batch 5000');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_stock_outs(5000, 0)$$) -> 'rows') r
  WHERE r ->> 'note' = 'only 901'), 1::bigint, 'N27 allowed: the waiter lists 901''s cola stock outs');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_stock_outs(5000, 0)$$) -> 'rows') r
  WHERE r ->> 'note' = 'only 902'), 0::bigint, 'N27 901 never sees 902''s stock out of the same product id');
SELECT is((atk.val(atk.owner(901), $$SELECT public.list_stock_outs(5000, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.product_finish_movement m JOIN public.product_finish f ON f.id_business = m.id_business AND f.id = m.id_product_finish
    WHERE m.id_business = 901 AND f.id_product = 5000 AND m.type <> 'sold' AND m.id_reversed_movement IS NULL), 'N27 ... and counts only its own');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.list_stock_outs(5000, 0)$$, 'STAFF_INACTIVE', 'N27 a suspended login lists stock outs');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.list_stock_outs(5000, 0)$$, 'NO_PERMISSION', 'N27 a customer lists stock outs');
SELECT atk.refused(atk.owner(901), $$SELECT public.list_stock_outs(999999, 0)$$, 'NOT_FOUND', 'N27 a product that does not exist');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_stock_outs(%s)', a), 'INVALID_VALUE', 'N27 list_stock_outs(' || a || ')')
  FROM unnest(ARRAY['5000, -1', '5000, NULL', '5000, 100001']) a;

SELECT * FROM finish();
ROLLBACK;
