-- sql_test/attack/05_input_abuse.sql — categories G (bad inputs) and F (values only the database may decide).
-- Every refused call also changes nothing (atk.refused compares every table before and after).
-- REQUEST VALIDATION RULE, MINIMUM INPUT RULE.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- G01: bad quantities in every function that takes one. 'NaN' was a bug, fixed by 0039 and 0040:
-- Postgres orders NaN above every number, so "quantity > 0" lets it through.
CREATE TEMP TABLE qty_fn (label text, sql text) ON COMMIT DROP;
INSERT INTO qty_fn VALUES
  ('send_order', $$SELECT public.send_order(gen_random_uuid(), 5000, jsonb_build_array(jsonb_build_object('id_product', 5000, 'quantity', %s::numeric)))$$),
  ('receive_stock', $$SELECT public.receive_stock(gen_random_uuid(), 5000, %s, 100, 5000)$$),
  ('record_damage', 'SELECT public.record_damage(gen_random_uuid(), 5000, %s)'),
  ('record_write_off', 'SELECT public.record_write_off(gen_random_uuid(), 5000, %s)'),
  ('record_consumption', 'SELECT public.record_consumption(gen_random_uuid(), 5000, %s)'),
  ('record_return_to_supplier', 'SELECT public.record_return_to_supplier(gen_random_uuid(), 5000, %s)'),
  ('correct_batch', $$SELECT public.correct_batch(5000, %s, 750, 'recount')$$),
  ('checkout_order', $$SELECT public.checkout_order(gen_random_uuid(), 901, jsonb_build_array(jsonb_build_object('id_product', 5000, 'quantity', %s::numeric)), 'takeaway', 5001, NULL)$$),
  ('return_items', $$SELECT public.return_items(gen_random_uuid(), 5000, jsonb_build_array(jsonb_build_object('id_reservation_order', (SELECT min(id) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000), 'quantity', %s::numeric)), true, 'cash', 'x')$$);

SELECT ok(atk.run(CASE WHEN f.label = 'checkout_order' THEN atk.cust(atk.c(1)) ELSE atk.owner(901) END, format(f.sql, v)) <> 'ok',
          'G01 ' || f.label || ' refuses quantity ' || v)
  FROM qty_fn f, unnest(ARRAY['0', '-1', 'NULL', '1e15', '''-Infinity''::numeric']) v ORDER BY f.label, v;

-- every function refuses NaN (0039, 0040)
SELECT ok(atk.run(atk.owner(901), format(f.sql, '''NaN''::numeric')) <> 'ok', 'G01 ' || f.label || ' refuses quantity NaN')
  FROM qty_fn f WHERE f.label IN ('send_order', 'receive_stock', 'record_return_to_supplier', 'correct_batch', 'return_items') ORDER BY f.label;
SELECT ok(atk.run(CASE WHEN f.label = 'checkout_order' THEN atk.cust(atk.c(1)) ELSE atk.owner(902) END, format(replace(f.sql, '901', '902'), '''NaN''::numeric')) <> 'ok',
          'G01 ' || f.label || ' refuses quantity NaN')
  FROM qty_fn f WHERE f.label IN ('checkout_order', 'record_consumption', 'record_damage', 'record_write_off') ORDER BY f.label;

-- the consequence, end to end (business 903, untouched above): a NaN damage makes the stock NaN, and NaN is "enough" for any sale
SELECT isnt(atk.run(atk.owner(903), $$SELECT public.record_damage(gen_random_uuid(), 5000, 'NaN'), public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":50000}]')$$),
  'ok', 'G01 a NaN damage, then 50,000 cans sold from 10');
SELECT is((SELECT count(*) FROM public.product_finish WHERE quantity = 'NaN' OR item_left = 'NaN'), 0::bigint, 'G01 no batch holds NaN');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE quantity = 'NaN'), 0::bigint, 'G01 no bill line holds NaN');

-- G01: money amounts (bigint): 0, negative, huge
SELECT ok(atk.run(atk.owner(901), format(x, v)) NOT IN ('ok'), 'G01 ' || split_part(x, '(', 1) || ' refuses amount ' || v)
  FROM unnest(ARRAY[
    $$SELECT public.record_payment(gen_random_uuid(), 5000, %s, 5000, 'cash')$$,
    $$SELECT public.record_expenditure(gen_random_uuid(), NULL, %s, 5000, 'cash')$$,
    $$SELECT public.refund_bill(gen_random_uuid(), 5000, %s, 'cash', 'x')$$,
    $$SELECT public.record_invoice_payment(gen_random_uuid(), 5000, 'payment', %s, 5000, 'cash')$$,
    $$SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5000, %s, 5000, 'cash')$$,
    $$SELECT public.set_product_price(5000, %s)$$,
    $$SELECT public.set_product_prep_cost(5001, %s)$$]) x,
  unnest(ARRAY['0', '-1', 'NULL']) v
 WHERE NOT (x LIKE '%set_product_p%' AND v = '0');
SELECT ok(atk.run(atk.owner(901), format($$SELECT public.record_payment(gen_random_uuid(), 5000, 1000, 5000, 'cash', %s, 5000)$$, v)) <> 'ok',
  'G01 record_payment refuses change ' || v) FROM unnest(ARRAY['-1', '2000']) v;

-- F03: exchange rates
SELECT ok(atk.run(atk.owner(901), format($$SELECT public.set_exchange_rate(5001, %s, 'base_per_unit')$$, v)) <> 'ok',
  'F03 set_exchange_rate refuses ' || v) FROM unnest(ARRAY['0', '-1', 'NULL', '''Infinity''::numeric', '1e30']) v;
SELECT isnt(atk.run(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 'NaN', 'base_per_unit')$$), 'ok', 'F03 set_exchange_rate refuses NaN');
SELECT ok(atk.run(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'sideways')$$) <> 'ok', 'F03 an unknown rate direction');

-- F02, F04, F05: values the database decides
SELECT atk.refused(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5000, 100, 999999, 'cash')$$, 'NOT_FOUND', 'F02 a currency that does not exist');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901,
  '[{"id_product":5000,"quantity":1,"price":1,"id_customer":"00000000-0000-4000-8000-0000000000c1","id_business":902}]', 'takeaway', 5000, NULL)$$,
  'F04 setup: a checkout line that carries a price, a customer and a business of its own');
SELECT is((SELECT id_customer::text || '/' || id_business FROM public.reservation_order_pending ORDER BY id DESC LIMIT 1),
  atk.c(5)::text || '/901', 'F04 the extra keys are ignored: the order is c5''s, at 901');
SELECT ok(NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'reservation_order_pending'
  AND column_name IN ('price', 'price_sell')), 'F04 a pending order has no price column to fill: the price is read at approval');
-- F01: no granted function takes a price, total, rate, business, staff, customer or date input (except the listed ones)
-- (a scan of names only; the full check is the input list, F06 in 11_input_list.sql)
SELECT ok(false, 'F01 ' || p.proname || ' takes ' || a)
  FROM pg_proc p, unnest(p.proargnames) a
 WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
   AND (a ~ '^p_(id_customer$|price_sell|price_buy|total|final_total|paid$|exchange_rate|cost_base|created_at|item_left)'
        OR (a = 'p_id_business' AND p.prosrc LIKE '%fn_staff_login%'))   -- a customer picks the business; staff never do
   AND p.proname NOT IN ('register_business')
   -- the supplier's charge for a batch, the one cost a user alone knows (MINIMUM INPUT RULE, BATCH TOTAL RULE)
   AND NOT (a = 'p_total_cost' AND p.proname IN ('receive_stock', 'correct_batch'));
SELECT pass('F01 the input-name scan ran');

-- G02: NULL in every argument of every granted function: a coded refusal, never a crash with raw text
SELECT ok(r ~ '^[A-Z_]+$' OR r IN ('ok', '23502'),   -- an error code of ERROR LAYERS RULE, or a NOT NULL column
          'G02 ' || fn || ' with every argument NULL answers ' || r)
  FROM (SELECT p.proname AS fn,
               atk.try(CASE WHEN p.proname IN (SELECT proname FROM pg_proc q WHERE q.prosrc LIKE '%fn_customer_login()%') THEN atk.cust(atk.c(1))
                            WHEN p.proname IN ('apply_sync_batch', 'push_system_errors') THEN atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901')
                            WHEN p.proname IN ('mark_lines_printed_cloud', 'set_pending_order_status') THEN atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901')
                            ELSE atk.owner(901) END,
                       format('SELECT public.%I(%s)', p.proname, (SELECT string_agg('NULL', ', ') FROM generate_series(1, p.pronargs)))) AS r
          FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
           AND p.proname NOT IN ('close_business', 'delete_customer_account', 'go_back_to_cloud', 'fn_rls_staff_business', 'fn_rls_server_business')) x
 ORDER BY fn;

-- G03: broken claims are refused. A raw cast error (22P02) is acceptable: claims are signed by Supabase Auth or the
-- local server, so a login can never send "abc" itself; this only checks that nothing goes through.
SELECT ok(atk.run(c, $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) <> 'ok', 'G03 claims ' || c::text || ' are refused cleanly')
  FROM unnest(ARRAY['{"role":"authenticated"}', '{"role":"authenticated","id_business":"","id_staff":""}',
                    '{"role":"authenticated","id_business":"abc","id_staff":"5003"}', '{"role":"authenticated","id_business":901}',
                    '{"role":"authenticated","id_business":901,"id_staff":"5003.5"}', '{"role":"authenticated","id_business":[901],"id_staff":5003}']::jsonb[]) c;
SELECT ok(atk.run(c, 'SELECT public.add_contact(''07700000001'')') <> 'ok', 'G03 customer claims ' || c::text || ' are refused cleanly')
  FROM unnest(ARRAY['{"role":"authenticated"}', '{"role":"authenticated","sub":""}', '{"role":"authenticated","sub":"not-a-uuid"}']::jsonb[]) c;

-- G04: names
SELECT ok(atk.run(atk.owner(901), format('SELECT public.add_staff(%L, ''Pass#1234'')', v)) <> 'ok', 'G04 username ' || left(v, 20) || ' refused')
  FROM unnest(ARRAY['', '   ', 'ab', repeat('a', 51), 'Waiter', 'wai ter', 'وائل', 'waiter' || chr(8203), 'a@b']) v;
SELECT ok(atk.run(atk.owner(901), format('SELECT public.create_supplier(gen_random_uuid(), %L, NULL)', v)) <> 'ok', 'G04 supplier name ' || quote_literal(left(v, 10)) || ' refused')
  FROM unnest(ARRAY['', '   ', NULL]) v;
SELECT ok(atk.run(atk.owner(901), format('SELECT public.add_currency(%L, ''X'')', v)) <> 'ok', 'G04 currency code ' || v || ' refused')
  FROM unnest(ARRAY['usd', 'US', 'USDD', 'IQD', '12$']) v;

-- G05: rows that were removed
SELECT atk.allowed(atk.owner(901), format('SELECT public.cancel_order_line(%s, true)', o.id), 'setup: the cola taken off open bill ' || o.id_reservation || ' (PRODUCT_ON_OPEN_BILL)')
  FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
 WHERE o.id_business = 901 AND o.id_product = 5000 AND o.parent_order_id IS NULL AND NOT o.is_deleted AND NOT r.is_discharged;
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_write_off(gen_random_uuid(), %s, %s)$$, id, item_left), 'G05 setup: the cola left is written off (PRODUCT_HAS_STOCK)')
  FROM public.product_finish WHERE id_business = 901 AND id_product = 5000 AND item_left > 0;
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_product(5000, 5000, '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'piece', false, true, true)$$, 'G05 setup: remove the cola');
SELECT ok(atk.run(atk.owner(901), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":1}]'')') <> 'ok', 'G05 a removed product is not sold');
SELECT ok(atk.run(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5001, NULL)$$) <> 'ok',
  'G05 a removed product is not ordered from the app');
SELECT (atk.val(atk.owner(901), $$SELECT public.create_place(gen_random_uuid(), 88)$$) ->> 'id') AS p88 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_place(%s, 88, NULL, 'available', true)$$, :p88), 'G05 setup: remove table 88');
SELECT ok(atk.run(atk.owner(901), format($$SELECT public.create_booking(gen_random_uuid(), %s, now() + interval '1 day', 2, 'Omar', NULL)$$, :p88)) <> 'ok', 'G05 a removed table is not booked');
SELECT ok(atk.run(atk.owner(901), format($$SELECT public.open_bill(gen_random_uuid(), %s, 'on_site')$$, :p88)) <> 'ok', 'G05 a removed table gets no bill');

-- G06: SQL text and wrong JSON shapes
SELECT atk.allowed(atk.owner(902), $$SELECT public.create_supplier(gen_random_uuid(), 'x''); DROP TABLE public.reservation; --', NULL)$$, 'G06 SQL text as a name is just text');
SELECT ok(to_regclass('public.reservation') IS NOT NULL, 'G06 the table is still there');
SELECT ok(atk.run(atk.cust(atk.c(1)), format($$SELECT public.checkout_order(gen_random_uuid(), 901, %L, 'takeaway', 5001, NULL)$$, v)) <> 'ok',
  'G06 checkout lines ' || v || ' refused')
  FROM unnest(ARRAY['{}', '"x"', '[1]', '[{"id_product":"x","quantity":1}]', '[{"id_product":5000}]', '[]', 'null', '[{"id_product":5000,"quantity":"1; DROP"}]']) v;
SELECT ok(atk.run(atk.owner(901), format($$SELECT public.return_items(gen_random_uuid(), 5000, %L, true, 'cash', 'x')$$, v)) <> 'ok',
  'G06 return_items items ' || v || ' refused') FROM unnest(ARRAY['{}', '[1]', '[]', '[{"quantity":1}]']) v;

-- G07: the table name in a sync push
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT ok(atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)',
  jsonb_build_array(jsonb_build_object('queue_id', 1, 'table_name', t, 'op', 'upsert', 'payload', '{"id":1,"id_business":901}'::jsonb))::text)) IN ('ok', 'SYNC_ROW_FAILED', '42P01', '3F000'),
  'G07 table name ' || t || ' cannot run SQL') FROM unnest(ARRAY['reservation; DROP TABLE public.log', '"log"', 'pg_authid', 'auth.users', '../x', 'business_sync']) t;
SELECT ok(to_regclass('public.log') IS NOT NULL, 'G07 the log table is still there');
SELECT is((SELECT count(*) FROM public.business_sync WHERE id_business = 901), 1::bigint, 'G07 business_sync (never synced) was not touched');
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;

-- G09 (0083, INPUT SIZE RULE): the functions refuse text that is too long, with a clear code, and save nothing
SELECT atk.refused(atk.cust(atk.c(3)), format($$SELECT public.checkout_order(gen_random_uuid(), 901, %L, 'takeaway')$$,
  jsonb_build_array(jsonb_build_object('id_product', 5001, 'quantity', 1, 'note', repeat('x', 501)))::text), 'INVALID_VALUE', 'G09 an app order''s note of 501 characters');
SELECT atk.allowed(atk.cust(atk.c(3)), format($$SELECT public.checkout_order(gen_random_uuid(), 901, %L, 'takeaway')$$,
  jsonb_build_array(jsonb_build_object('id_product', 5001, 'quantity', 1, 'note', repeat('x', 500)))::text), 'G09 allowed: a note of 500 characters');
SELECT atk.refused(atk.cust(atk.c(3)), format($$SELECT public.save_push_subscription(%L, 'k', 'a', 'en', 'customer')$$, 'https://fcm.googleapis.com/fcm/send/' || repeat('x', 2000)),
  'INVALID_VALUE', 'G09 a push address of over 2000 characters');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/g09', %L, 'a', 'en', 'staff')$$, repeat('k', 201)),
  'INVALID_VALUE', 'G09 a staff push key of 201 characters');

-- G08: bookings
SELECT ok(atk.run(atk.owner(901), format($$SELECT public.create_booking(gen_random_uuid(), 5000, %s, %s, 'Omar', NULL, %s)$$, a, b, c)) <> 'ok',
  'G08 booking for ' || a || ', ' || b || ' people, leaving ' || c || ' refused')
  FROM (VALUES ($$now() + interval '1 day'$$, '0', 'NULL'), ($$now() + interval '1 day'$$, '-1', 'NULL'),
               ($$now() + interval '3 days'$$, '2', $$now() + interval '2 days'$$), ('NULL', '2', 'NULL')) v(a, b, c);


-- M03: after everything above, every stored total still equals its true count (the nightly check finds nothing)
SELECT is(atk.drift(), '', 'M03 no cache differs from its rows after this file''s actions');

-- G20 (0057, LOOK-ALIKE NAME RULE): usernames and supplier emails differing only by capitals are refused. 901 has 'waiter'.
SELECT atk.refused(atk.owner(901), $$SELECT public.add_staff('Waiter', 'Pass#1234')$$, 'USERNAME_TAKEN', 'G20 add "Waiter" next to "waiter"');
SELECT atk.refused(atk.owner(901), $$SELECT public.add_staff('WAITER', 'Pass#1234')$$, 'USERNAME_TAKEN', 'G20 add "WAITER" next to "waiter"');
SELECT atk.refused(atk.owner(901), $$SELECT public.update_staff(5002, 'WaItEr', NULL, true, false)$$, 'USERNAME_TAKEN', 'G20 rename "nobody" to "WaItEr"');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_owner_pos_login('Waiter', 'Pass#1234')$$, 'USERNAME_TAKEN', 'G20 the owner''s POS login as "Waiter"');
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff(5001, 'Waiter', NULL, true, false)$$, 'G20 allowed: the waiter''s own name with capitals');
SELECT is((SELECT username FROM public.staff WHERE id_business = 901 AND id = 5001), 'waiter', 'G20 usernames are saved in lowercase');
SELECT atk.allowed(atk.owner(902), $$SELECT public.add_staff('Ali', 'Pass#1234')$$, 'G20 setup: the clinic has "Ali"');
SELECT atk.allowed(atk.owner(903), $$SELECT public.add_staff('ali', 'Pass#1234')$$, 'G20 allowed: another business''s "ali"');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.create_supplier(gen_random_uuid(), 'Noor', 'sales@noor.com')$$, 'G20 setup: a supplier with sales@noor.com');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.create_supplier(gen_random_uuid(), 'Noor again', 'Sales@Noor.COM')$$, 'EMAIL_TAKEN',
  'G20 the same supplier email with capitals');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.update_supplier(5000, 'Al-Noor', 'SALES@noor.com', true, false)$$, 'EMAIL_TAKEN',
  'G20 another supplier changed to that email with capitals');
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.create_supplier(gen_random_uuid(), 'Noor', 'Sales@Noor.com')$$, 'G20 allowed: another business''s supplier');
SELECT is((SELECT email FROM public.supplier WHERE id_business = 902 AND name = 'Noor'), 'Sales@Noor.com', 'G20 a supplier email is saved as typed');
SELECT ok((SELECT bool_and(prosrc ~ 'lower\((username|email)\)') FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND proname IN ('add_staff', 'update_staff', 'create_supplier', 'update_supplier')),
  'G20 GUARD the four functions still compare ignoring capitals');

-- G10 (0099, INPUT SIZE RULE): a staff order line's note has at most 500 characters, like an app order's. Fails on the
-- code before 0099, where a page of text went onto the kitchen ticket.
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS g10 \gset
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s, jsonb_build_array(jsonb_build_object('id_product', 5001, 'quantity', 1, 'note', %L)))$$,
  :g10, repeat('x', 501)),
  'INVALID_VALUE', 'G10 a 501-character note on an order line');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s, jsonb_build_array(jsonb_build_object('id_product', 5001, 'quantity', 1, 'note', %L)))$$,
  :g10, repeat('x', 500)),
  'G10 allowed: a 500-character note');

-- G10b (0195, SEND ORDER RULE): the refusal names the dish whose note is too long (its product), the first one in the
-- order sent, never the bill, and saves nothing. Fails on the code before 0195, which named only the bill.
CREATE FUNCTION pg_temp.refusal(p_claims jsonb, p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v_detail text;
BEGIN
  PERFORM set_config('request.jwt.claims', p_claims::text, true);
  BEGIN
    SET LOCAL ROLE authenticated;
    EXECUTE p_sql;
    RESET ROLE;
    RETURN NULL;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL;
    RETURN v_detail::jsonb;
  END;
END $$;
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s, jsonb_build_array(
    jsonb_build_object('id_product', 5000, 'quantity', 1, 'note', 'no ice'),
    jsonb_build_object('id_product', 5001, 'quantity', 1, 'note', %L)))$$, :g10, repeat('x', 501)),
  'INVALID_VALUE', 'G10b a send whose 2nd dish has a long note: refused, nothing saved');
SELECT is(pg_temp.refusal(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s, jsonb_build_array(
    jsonb_build_object('id_product', 5000, 'quantity', 1, 'note', 'no ice'),
    jsonb_build_object('id_product', 5001, 'quantity', 1, 'note', %L)))$$, :g10, repeat('x', 501))) - 'code',
  '{"table": "product", "id": 5001}'::jsonb, 'G10b the refusal names the dish with the long note, not the bill');
SELECT is(pg_temp.refusal(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s, jsonb_build_array(
    jsonb_build_object('id_product', 5001, 'quantity', 1, 'note', %L),
    jsonb_build_object('id_product', 5000, 'quantity', 1, 'note', %L)))$$, :g10, repeat('x', 501), repeat('y', 600))) - 'code',
  '{"table": "product", "id": 5001}'::jsonb, 'G10b two long notes: the first in the order sent is named');

SELECT * FROM finish();
ROLLBACK;
