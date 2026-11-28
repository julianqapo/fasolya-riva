-- sql_test/attack/30_checkout_limit.sql — category F07 (0143, INPUT SIZE RULE): one app checkout holds at most 1,000 different
-- items, the same limit as a staff "Send" (0112). Anyone who signs up can check out, and saving an order holds the
-- restaurant's business lock: before 0143 one checkout of 20,000 items held Riva's lock for 3.5 seconds (no waiter could
-- send, pay or close a bill) and left 20,000 waiting lines on her Online orders screen. A quantity is never limited.
-- Customer c1 is seated at the restaurant 901 (bill 5000).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.lines(p_n int, p_qty numeric) RETURNS text LANGUAGE sql AS
  $$ SELECT (SELECT jsonb_agg(jsonb_build_object('id_product', 5001, 'quantity', p_qty)) FROM generate_series(1, p_n))::text $$;

SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.checkout_order(gen_random_uuid(), 901, %L, ''on_site'', NULL, NULL)', pg_temp.lines(1001, 1)),
  'TOO_MANY_ITEMS', 'F07 a checkout of 1,001 different items: refused, nothing saved');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.checkout_order(gen_random_uuid(), 901, %L, ''on_site'', NULL, NULL)', pg_temp.lines(20000, 1)),
  'TOO_MANY_ITEMS', 'F07 a checkout of 20,000 items: refused, nothing saved');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.checkout_order(gen_random_uuid(), 901, %L, ''on_site'', NULL, NULL)', pg_temp.lines(1000, 1)),
  'F07 allowed: a checkout of 1,000 items');
SELECT is((SELECT count(*) FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(1)), 1000::bigint,
  'F07 the 1,000 lines wait for staff');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":60}]', 'on_site', NULL, NULL)$$,
  'F07 allowed: one item, any quantity (60 dishes are one item)');

SELECT * FROM finish();
ROLLBACK;
