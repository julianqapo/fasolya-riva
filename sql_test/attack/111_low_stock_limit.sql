-- sql_test/attack/111_low_stock_limit.sql — LOW STOCK RULE (0353): the owner's number for a product, set, changed and cleared only by
-- receive_stock, only for a product sold from stock, only a real number above 0; list_stock answers, filters and counts it, from product.item_left (0368).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
CREATE FUNCTION pg_temp.lim(b bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT trim_scale((atk.val(atk.owner(b), $$SELECT public.list_stock('all', 'Cola', 'name', false, 'en', 0)$$) -> 'rows' -> 0 ->> 'low_stock_limit')::numeric)::text $f$;
-- how many Colas the Low filter lists / how many it counts under All
CREATE FUNCTION pg_temp.low(b bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT (atk.val(atk.owner(b), $$SELECT public.list_stock('low', 'Cola', 'name', false, 'en', 0)$$) ->> 'total') || '/' ||
         (atk.val(atk.owner(b), $$SELECT public.list_stock('all', 'Cola', 'name', false, 'en', 0)$$) -> 'counts' ->> 'low') $f$;
SELECT item_left AS had FROM public.product WHERE id_business = 901 AND id = 5000 \gset
SELECT is(pg_temp.low(901), '0/0', 'LS01 none set: never Low');
SELECT is(pg_temp.lim(901), NULL, 'LS01 none set: no warning');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.set_low_stock_limit(5000, 5)', 'LS02 allowed: 5');
SELECT is(pg_temp.lim(901), '5', 'LS02 Inventory answers 5');
SELECT count(*) AS logs FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = 5000 \gset
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.set_low_stock_limit(5000, 5)', 'LS02 allowed: the same again');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = 5000), :logs::bigint, 'LS02 the same writes no Log row');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.set_low_stock_limit(5000, 2.5)', 'LS03 allowed: changed to 2.5');
SELECT is(pg_temp.lim(901), '2.5', 'LS03 answered');
SELECT is(pg_temp.lim(902), NULL, 'LS03 another business''s cola has none');
-- LS04 at the number itself it is Low, one above it is not, and it only warns: a sale past it goes on
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.set_low_stock_limit(5000, %s)', :had - 1), 'LS04 setup: one below what is left');
SELECT is(pg_temp.low(901), '0/0', 'LS04 one above its limit: not Low');
SELECT atk.allowed(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":1}]')$$, 'LS04 allowed: one sold');
SELECT is(pg_temp.low(901), '1/1', 'LS04 at its limit: Low, listed and counted');
SELECT atk.allowed(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":1}]')$$, 'LS04 allowed: sold below the limit');
SELECT is(pg_temp.low(902), '0/0', 'LS04 another business''s cola is not');
-- refused, nothing saved
SELECT atk.refused(atk.staff(901, 5002), 'SELECT public.set_low_stock_limit(5000, 9)', 'NO_PERMISSION', 'LS05 a login with no permission');
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.set_low_stock_limit(5000, 9)', 'NO_PERMISSION', 'LS05 a waiter');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.set_low_stock_limit(5000, 9)', 'NO_PERMISSION', 'LS05 a customer');
SELECT atk.refused(atk.anon(), 'SELECT public.set_low_stock_limit(5000, 9)', '42501', 'LS05 not signed in');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.set_low_stock_limit(5000, %L)', v), c, 'LS06 a limit of ' || v)
  FROM (VALUES ('0', 'NEGATIVE_VALUE'), ('-1', 'NEGATIVE_VALUE'), ('NaN', 'NEGATIVE_VALUE'), ('Infinity', 'NEGATIVE_VALUE'), ('1.0005', 'QUANTITY_DECIMALS'), ('100000000000', 'NUMBER_TOO_BIG')) x(v, c);
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.set_low_stock_limit(5001, 5)', 'PRODUCT_IS_PREPARED', 'LS07 a dish made in the kitchen');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.set_low_stock_limit(999999, 5)', 'NOT_FOUND', 'LS07 no such product');
SELECT throws_ok(format('UPDATE public.product SET low_stock_limit = %L WHERE id_business = 901 AND id = 5000', v), '23514', NULL, 'LS08 ' || v || ' straight into the table')
  FROM unnest(ARRAY['0', '-1', 'NaN']) v;
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.set_low_stock_limit(5000, NULL)', 'LS09 allowed: cleared');
SELECT is(pg_temp.lim(901), NULL, 'LS09 no warning again');
-- LS10 a product never stocked, switched to made in the kitchen, loses its limit; renamed, it keeps it
SELECT atk.bought(atk.owner(901), 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece') AS tea \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_low_stock_limit(%s, 3)', :tea), 'LS10 setup: 3 for the tea');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_product(%s, 5000, '{"en":"Black tea","ar":"-","syr":"-","ku":"-"}', 'piece', false, true, false)$$, :tea), 'LS10 renamed');
SELECT is((SELECT low_stock_limit FROM public.product WHERE id_business = 901 AND id = :tea), 3.000, 'LS10 kept');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_product(%s, 5000, '{"en":"Black tea","ar":"-","syr":"-","ku":"-"}', 'piece', true, true, false)$$, :tea), 'LS10 made in the kitchen now');
SELECT is((SELECT low_stock_limit FROM public.product WHERE id_business = 901 AND id = :tea), NULL, 'LS10 gone');
-- LS11 what is left and Low are product.item_left, never added up again from the batches (0368); its trigger keeps it equal to
-- their sum, so both answer the same
SELECT item_left AS left_now FROM public.product WHERE id_business = 901 AND id = 5000 \gset
SELECT is((SELECT COALESCE(sum(item_left), 0) FROM public.product_finish WHERE id_business = 901 AND id_product = 5000), :left_now::numeric,
          'LS11 product.item_left is what the batches hold');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.set_low_stock_limit(5000, %s)', :left_now), 'LS11 setup: limit at what is left');
SELECT is(pg_temp.low(901), '1/1', 'LS11 at the limit: Low, listed and counted');
SELECT is(trim_scale((atk.val(atk.owner(901), $$SELECT public.list_stock('all', 'Cola', 'name', false, 'en', 0)$$) -> 'rows' -> 0 ->> 'left')::numeric)::text,
          trim_scale(:left_now::numeric)::text, 'LS11 left is product.item_left');
SELECT ok(pg_get_functiondef('public.list_stock(text, text, text, boolean, text, integer)'::regprocedure) ~ 'p\.item_left AS left_now'
          AND pg_get_functiondef('public.list_stock(text, text, text, boolean, text, integer)'::regprocedure) ~ 'p\.item_left <= p\.low_stock_limit',
          'LS11 list_stock reads left and Low from product.item_left');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.set_low_stock_limit(5000, NULL)', 'LS11 cleared again');
SELECT * FROM finish();
ROLLBACK;
