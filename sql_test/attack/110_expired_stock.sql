-- sql_test/attack/110_expired_stock.sql — list_stock says how many of the units left are expired (EXPIRED STOCK RULE, 0350), in the
-- business's own day; a batch is still good on its expiry date, and a sale still takes the expired batch first, never refused.
-- Fails before 0350: the answer had no expired_left.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
CREATE FUNCTION pg_temp.row(b bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT atk.val(atk.owner(b), $$SELECT public.list_stock('all', 'Yogurt', 'name', false, 'en', 0)$$) -> 'rows' -> 0 $f$;
CREATE FUNCTION pg_temp.batch(p bigint, n numeric, d date) RETURNS bigint LANGUAGE sql AS $f$
  SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, %s, 100, 'production', NULL, %L)$$, p, n, d)) ->> 'id_product_finish')::bigint $f$;
SELECT (atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Yogurt","ar":"-","syr":"-","ku":"-"}', 'piece', false)$$) ->> 'id')::bigint AS yog \gset
SELECT public.fn_business_today(901) AS today \gset
SELECT pg_temp.batch(:yog, 24, (:'today'::date + 30)) AS fresh, pg_temp.batch(:yog, 3, :'today'::date) AS last_day, pg_temp.batch(:yog, 2, NULL) AS nodate \gset
SELECT is((pg_temp.row(901) ->> 'expired_left')::numeric, 0::numeric, 'EX01 fresh, on its last day, or with no date: none expired');
SELECT pg_temp.batch(:yog, 10, (:'today'::date - 1)) AS old \gset
SELECT is((pg_temp.row(901) ->> 'left')::numeric || '/' || (pg_temp.row(901) ->> 'expired_left')::numeric, '39.000/10.000', 'EX02 39 left, 10 expired');
-- EX03 a sale is never refused and still takes the expired batch first
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_product_price(%s, 500)', :yog), 'EX03 setup: a price');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":%s,"quantity":4}]')$$, :yog), 'EX03 allowed: 4 sold');
SELECT is((pg_temp.row(901) ->> 'expired_left')::numeric, 6.000, 'EX03 6 expired left');
-- EX04 written off: the warning ends
SELECT atk.allowed(atk.owner(901), format('SELECT public.record_write_off(gen_random_uuid(), %s, 6)', :old), 'EX04 allowed: the 6 written off');
SELECT is((pg_temp.row(901) ->> 'expired_left')::numeric, 0::numeric, 'EX04 none expired any more');
-- EX05 a waiter sees it too, without any cost
SELECT is(atk.val(atk.staff(901, 5001), $$SELECT public.list_stock('all', 'Yogurt', 'name', false, 'en', 0)$$) -> 'rows' -> 0 ? 'expired_left', true, 'EX05 a waiter sees the count');
SELECT is(atk.val(atk.staff(901, 5001), $$SELECT public.list_stock('all', 'Yogurt', 'name', false, 'en', 0)$$) -> 'rows' -> 0 ->> 'value', NULL, 'EX05 but no value');
-- EX06 the Bill reads the expired batches from the table itself: the waiter's own business only
SELECT pg_temp.batch(:yog, 5, (:'today'::date - 1)) AS old2 \gset
SELECT is(atk.q(atk.staff(901, 5001), format('SELECT sum(item_left) FROM public.product_finish WHERE item_left > 0 AND expiry_date < %L AND id_product = %s', :'today', :yog))::numeric, 5.000, 'EX06 the waiter reads 5 expired');
SELECT is(atk.q(atk.staff(902, 5001), format('SELECT count(*) FROM public.product_finish WHERE expiry_date < %L AND id_product = %s', :'today', :yog)), '0', 'EX06 another business reads none of them');
SELECT * FROM finish();
ROLLBACK;
