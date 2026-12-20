-- sql_test/attack/55_list_inputs.sql — category F: a list from the caller is never trusted (REQUEST VALIDATION RULE,
-- 0192, 0193). Every item of a list is checked: its shape (an object, whole-number ids, number quantities, text notes),
-- and that each row it names is a row of what is being changed. A bad item is refused with its own code and saves
-- nothing (atk.refused compares every row of every table); before 0192/0193 some were ignored or failed with a raw
-- error the apps show as "Something went wrong".
-- L01 is the bug that started it: approve_online_order_cloud ignored an unticked line that was not in the order, so the
-- line the waiter refused was approved and billed. L09 is the guard: every function a login can call that takes a list
-- must be written below with where its list is checked, so a new one cannot skip it.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- L01: Sara (c5) orders a burger and a cola from 901 on the app; c1 orders one too (another order of the same place)
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1},{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'L01 setup: c5 orders two dishes');
SELECT order_group AS g5, min(id) AS line_a, max(id) AS line_b FROM public.reservation_order_pending
 WHERE id_business = 901 AND id_customer = atk.c(5) AND status = 'pending' GROUP BY order_group \gset
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5001, NULL)$$,
  'L01 setup: c1 orders too');
SELECT id AS other_line FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(1) AND status = 'pending' LIMIT 1 \gset
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, %L)$q$, :'g5', jsonb_build_array(jsonb_build_object('id', :other_line, 'reason', 'out of cola'))),
  'INVALID_VALUE', 'L01 an unticked line of another order: refused, never the whole order approved (failed before 0192)');
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, %L)$q$, :'g5', jsonb_build_array(jsonb_build_object('id', 999999999, 'reason', 'x'))),
  'INVALID_VALUE', 'L01 an unticked line that does not exist');
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, %L)$q$, :'g5', '{"id": 1}'),
  'INVALID_VALUE', 'L01 the unticked lines not a list');
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, %L)$q$, :'g5', jsonb_build_array(jsonb_build_object('id', :line_b::text || 'x', 'reason', 'x'))),
  'INVALID_VALUE', 'L01 an unticked line written as text');
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, %L)$q$, :'g5', jsonb_build_array(jsonb_build_object('id', :line_b, 'reason', jsonb_build_object('x', 1)))),
  'INVALID_VALUE', 'L01 a reason that is not text');
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, '[5]')$q$, :'g5'),
  'INVALID_VALUE', 'L01 an unticked line that is not {id, reason}');
SELECT atk.allowed(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, %L)$q$, :'g5', jsonb_build_array(jsonb_build_object('id', :line_b, 'reason', 'out of cola'))),
  'L01 allowed: the burger approved, the cola of the same order refused');
SELECT is((SELECT string_agg(status::text, ',' ORDER BY id) FROM public.reservation_order_pending WHERE id_business = 901 AND order_group = :'g5'),
  'approved,rejected', 'L01 the refused line is rejected, the other approved');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending = :line_b), 0::bigint, 'L01 the refused line never reaches the bill');
SELECT is((SELECT status::text FROM public.reservation_order_pending WHERE id_business = 901 AND id = :other_line), 'pending', 'L01 the other order is untouched');

-- L02: an app checkout's items, each an object with a whole-number product, a number quantity, a text note or none
SELECT atk.refused(atk.cust(atk.c(5)), format($q$SELECT public.checkout_order(gen_random_uuid(), 901, %L, 'takeaway', 5000, NULL)$q$, x.l), 'INVALID_VALUE', 'L02 ' || x.why)
  FROM (VALUES ('[{"id_product":"abc","quantity":1}]', 'a product written as text (a raw error before 0192)'),
               ('[{"id_product":5000.5,"quantity":1}]', 'a product that is not a whole number'),
               ('[{"id_product":5000,"quantity":"x"}]', 'a quantity written as text (a raw error before 0192)'),
               ('[{"id_product":5000,"quantity":1,"note":{"a":1}}]', 'a note that is not text (saved as JSON before 0192)'),
               ('[5]', 'an item that is not an object'),
               ('{"id_product":5000,"quantity":1}', 'not a list')) x(l, why);

-- L03: what comes back, each an object with a whole-number line and a number quantity
SELECT atk.refused(atk.owner(901), format($q$SELECT public.return_items(gen_random_uuid(), 5000, %L, false, 'cash', 'returned')$q$, x.l), 'INVALID_VALUE', 'L03 ' || x.why)
  FROM (VALUES ('[{"id_reservation_order":"abc","quantity":1}]', 'a line written as text (a raw error before 0193)'),
               ('[{"id_reservation_order":1,"quantity":"x"}]', 'a quantity written as text (a raw error before 0193)'),
               ('[5]', 'an item that is not an object'),
               ('{"a":1}', 'not a list')) x(l, why);

-- L04: a section's or product's name: exactly en, ar, syr and ku, each a text of at most 120 characters (fn_name_valid)
CREATE TEMP TABLE bad_name (why text, n jsonb) ON COMMIT DROP;
INSERT INTO bad_name VALUES
  ('a fifth language', '{"en":"Tea","ar":"-","syr":"-","ku":"-","fr":"The"}'),
  ('a name that is a list in place of a text', '{"en":{"x":1},"ar":"-","syr":"-","ku":"-"}'),
  ('a name that is a number', '{"en":5,"ar":"-","syr":"-","ku":"-"}'),
  ('a language missing', '{"en":"Tea","ar":"-","syr":"-"}'),
  ('not an object', '["en","ar","syr","ku"]'),
  ('121 characters', jsonb_build_object('en', repeat('x', 121), 'ar', '-', 'syr', '-', 'ku', '-'));
SELECT atk.refused(atk.owner(901), format($q$SELECT public.create_menu(gen_random_uuid(), %L)$q$, n), 'INVALID_VALUE', 'L04 create_menu: ' || why) FROM bad_name;
SELECT atk.refused(atk.owner(901), format($q$SELECT public.update_menu(5000, %L, false)$q$, n), 'INVALID_VALUE', 'L04 update_menu: ' || why) FROM bad_name;
SELECT atk.refused(atk.owner(901), format($q$SELECT public.create_product(gen_random_uuid(), 5000, %L, 'piece')$q$, n), 'INVALID_VALUE', 'L04 create_product: ' || why) FROM bad_name;
SELECT atk.refused(atk.owner(901), format($q$SELECT public.update_product(5000, 5000, %L, 'piece', false, true, false)$q$, n), 'INVALID_VALUE', 'L04 update_product: ' || why) FROM bad_name;
SELECT atk.allowed(atk.owner(901), format($q$SELECT public.create_menu(gen_random_uuid(), %L)$q$, jsonb_build_object('en', repeat('x', 120), 'ar', '', 'syr', '', 'ku', '')),
  'L04 allowed: 120 characters, the other languages empty');

-- L05: a staff "Send": each item's shape (0107), the same as an app checkout
SELECT atk.refused(atk.owner(901), format($q$SELECT public.send_order(gen_random_uuid(), 5000, %L)$q$, x.l), 'INVALID_VALUE', 'L05 ' || x.why)
  FROM (VALUES ('[{"id_product":"abc","quantity":1}]', 'a product written as text'),
               ('[{"id_product":5000,"quantity":1,"note":{"a":1}}]', 'a note that is not text')) x(l, why);

-- L09 GUARD: every function a login can call that takes a list (jsonb or an array) is written here, with where its
-- list is checked. A new one fails until someone decides how each of its items is checked.
CREATE TEMP TABLE list_checked (fn text PRIMARY KEY, where_checked text NOT NULL) ON COMMIT DROP;
INSERT INTO list_checked VALUES
  ('approve_online_order_cloud', 'L01'), ('checkout_order', 'L02; 07_orders_and_payments I01'), ('return_items', 'L03; 73_several_on_the_tab ST08'), ('close_bill', '73_several_on_the_tab ST02'),
  ('refund_bill', '73_several_on_the_tab ST08'), ('correct_transaction', '73_several_on_the_tab ST06'),
  ('create_menu', 'L04'), ('update_menu', 'L04'), ('create_product', 'L04'), ('update_product', 'L04'),
  ('send_order', 'L05; 07_orders_and_payments I15'), ('set_product_description', '32_product_description'),
  ('create_invoice_with_stock', '104_invoice_lines_and_barcode IL03'), ('receive_stock_lines', '104_invoice_lines_and_barcode IL03, IL07'),
  ('read_costs', 'a read of this business only: an id of another business or none gives nothing; 1 to 1000 ids'),
  ('fn_rls_staff_business_with', 'a read-policy helper: the codes are only compared with the login''s permissions'),
  ('apply_sync_batch', 'the shop PC''s login only: 18_sync_push'), ('push_system_errors', 'the shop PC''s login only: 40_local_server_error_log'),
  ('set_pending_order_status', 'the shop PC''s login only, each line only if still waiting: 42_shop_pc_online_orders'),
  ('mark_bill_requests_sent', 'the shop PC''s login only: 52_hybrid_push_and_bill_requests'),
  ('mark_online_payments_taken', 'the shop PC''s login only: 95_pay_online_shop_pc'),
  ('mark_lines_printed_cloud', 'the shop PC''s login only: 49_printing'), ('get_sync_checksum', 'the shop PC''s login only: 46_sync_checksum'),
  ('list_bill_history', 'a read of this business only: another business''s bill never matches; at most 5,000: 100_bill_history BH05, BH06'),
  ('list_bill_guests', 'a read of this business only; at most 50: 100_bill_history BH05, BH06'),
  ('list_bill_guests_server', 'the shop PC''s login only, at most 50: 100_bill_history BH07'),
  ('admin_mark_alerts_seen', 'an admin only; 1 to 500 alert ids, none empty, any id not an alert left alone: 123_admin_readouts F01, S07');
SELECT is((SELECT COALESCE(string_agg(DISTINCT p.proname, ', ' ORDER BY p.proname), '')
             FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public'
              AND (has_function_privilege('authenticated', p.oid, 'EXECUTE') OR has_function_privilege('anon', p.oid, 'EXECUTE'))
              AND EXISTS (SELECT 1 FROM unnest(p.proargtypes) t WHERE t = 'jsonb'::regtype OR (SELECT typcategory FROM pg_type WHERE oid = t) = 'A')
              AND p.proname NOT IN (SELECT fn FROM list_checked)), '',
  'L09 GUARD every function a login can call that takes a list is written in list_checked, with where its items are checked');

SELECT * FROM finish();
ROLLBACK;
