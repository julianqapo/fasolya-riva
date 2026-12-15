-- sql_test/attack/109_unit_cost.sql — UNIT COST RULE (0349): the cost of one unit keeps 6 decimals, every total 3, so stock kept in
-- grams or pieces is worth what was paid for it. Fails before 0349: UC01 said the flour was worth 0, UC02 the napkins 10.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
CREATE FUNCTION pg_temp.prod(n text) RETURNS bigint LANGUAGE sql AS $f$
  SELECT (atk.val(atk.owner(901), format($$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"%s","ar":"-","syr":"-","ku":"-"}', 'g', false)$$, n)) ->> 'id')::bigint $f$;
CREATE FUNCTION pg_temp.row(n text) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT atk.val(atk.owner(901), format($$SELECT public.list_stock('all', '%s', 'value', true, 'en', 0)$$, n)) -> 'rows' -> 0 $f$;
SELECT pg_temp.prod('Flour') AS flour, pg_temp.prod('Napkin') AS napkin, pg_temp.prod('Sugar') AS sugar \gset

-- UC01 50,000 g for 18: 0.00036 a gram, worth 18
SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 50000, 18, 'production')$$, :flour)) ->> 'id_product_finish')::bigint AS b1 \gset
SELECT is((SELECT trim_scale(cost) || '/' || trim_scale(cost_base) FROM public.product_finish WHERE id_business = 901 AND id = :b1), '0.00036/0.00036', 'UC01 one gram costs 0.00036');
SELECT is((pg_temp.row('Flour') ->> 'value')::numeric || '/' || trim_scale((pg_temp.row('Flour') ->> 'cost_each')::numeric), '18.000/0.00036', 'UC01 Inventory: worth 18, 0.00036 a gram');
-- UC02 10,000 napkins for 5: worth 5, never 10
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 10000, 5, 'production')$$, :napkin), 'UC02 setup: 10,000 napkins for 5');
SELECT is((pg_temp.row('Napkin') ->> 'value')::numeric, 5.000, 'UC02 worth 5');
-- UC03 a sale of 10,000 g at 0.001 each costs 3.6, so its profit is 6.4
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_product_price(%s, 0.001)', :flour), 'UC03 setup: sold at 0.001 a gram');
SELECT profit AS p0 FROM public.reservation WHERE id_business = 901 AND id = 5000 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":%s,"quantity":10000}]')$$, :flour), 'UC03 10,000 g on bill 5000');
SELECT is((SELECT profit - :p0 FROM public.reservation WHERE id_business = 901 AND id = 5000), 6.400, 'UC03 the bill''s profit grew by 10 - 3.6');
SELECT is((SELECT trim_scale(price_buy) FROM public.reservation_order WHERE id_business = 901 AND id_product = :flour), 0.00036, 'UC03 the line keeps the cost of one gram');
-- UC04 corrected to 36: the batch, its sale and the profit follow
SELECT atk.allowed(atk.owner(901), format('SELECT public.correct_batch(%s, 50000, 36)', :b1), 'UC04 allowed: the flour really cost 36');
SELECT is((SELECT profit - :p0 FROM public.reservation WHERE id_business = 901 AND id = 5000), 2.800, 'UC04 the profit is 10 - 7.2');
-- UC05 on a dollar invoice: $18 at 1,310 is 0.4716 a gram; a return of 10,000 g takes a fifth off in both currencies
SELECT (atk.val(atk.owner(901), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5001)') ->> 'id_invoice')::bigint AS inv \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 50000, 18, 'purchase', %s)$$, :sugar, :inv)) ->> 'id_product_finish')::bigint AS b2 \gset
SELECT is((SELECT trim_scale(cost) || '/' || trim_scale(cost_base) FROM public.product_finish WHERE id_business = 901 AND id = :b2), '0.00036/0.4716', 'UC05 one gram in dollars and dinars');
SELECT is((SELECT trim_scale(total) || '/' || trim_scale(total_base) FROM public.invoice WHERE id_business = 901 AND id = :inv), '18/23580', 'UC05 the invoice is $18, 23,580 IQD');
SELECT atk.allowed(atk.owner(901), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 10000)', :b2), 'UC05 allowed: 10,000 g back');
SELECT is((SELECT trim_scale(total) || '/' || trim_scale(total_base) FROM public.invoice WHERE id_business = 901 AND id = :inv), '14.4/18864', 'UC05 the invoice went down by a fifth');
-- UC06 a typed amount still has at most 3 decimals, and a total is kept with 3
SELECT atk.refused(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 10, 0.0005, 'production')$$, :sugar), 'AMOUNT_DECIMALS', 'UC06 a total of 0.0005 typed');
SELECT atk.refused(atk.owner(901), format('SELECT public.set_product_price(%s, 0.0005)', :sugar), 'AMOUNT_DECIMALS', 'UC06 a price of 0.0005 typed');
-- UC07 catalog guard: only the cost of one unit has 6 decimals; every other money column stays numeric(19,3)
SELECT is((SELECT string_agg(c.relname || '.' || a.attname, ', ' ORDER BY c.relname, a.attname) FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid
  WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped AND format_type(a.atttypid, a.atttypmod) = 'numeric(22,6)'),
  'product_finish.cost, product_finish.cost_base, reservation_order.price_buy', 'UC07 the only columns with 6 decimals');
SELECT * FROM finish();
ROLLBACK;
