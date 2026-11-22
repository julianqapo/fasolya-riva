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
  ARRAY['booking', 'customer_block', 'customer_chat', 'customer_chat_message', 'customer_order_tracking', 'join_table', 'order_status',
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

SELECT * FROM finish();
ROLLBACK;
