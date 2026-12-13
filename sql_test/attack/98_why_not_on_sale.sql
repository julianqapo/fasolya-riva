-- sql_test/attack/98_why_not_on_sale.sql — category D23 (0305, 0306; owner, 2026-12-13: "if a product can't be ordered, then it
-- should not appear in the menu", "enforced on the database level"). fn_sale_reasons says why a product cannot be sold
-- (no_price, no_cost, no_stock; never the owner's own Active switch); the Bill lists only list_products_on_sale, the Menu table
-- shows the reasons and filters on them, the customer menu leaves out a dish with no kitchen cost, and the table of app orders
-- refuses one, also when written straight in.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
-- what the Bill of a waiter of business b gets (list_products_on_sale)
CREATE FUNCTION pg_temp.onsale(b bigint) RETURNS bigint[] LANGUAGE sql AS
  $f$ SELECT ARRAY(SELECT jsonb_array_elements_text(atk.val(atk.staff(b, 5001), 'SELECT to_jsonb(public.list_products_on_sale())'))::bigint) $f$;

-- the rows a real business makes: Ayran made here (no cost yet), Juice bought (no stock yet), Tea made here, switched off
SELECT (atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Ayran","ar":"-","syr":"-","ku":"-"}', 'piece', true)$$) ->> 'id')::bigint AS ayran \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Juice","ar":"-","syr":"-","ku":"-"}', 'piece', false)$$) ->> 'id')::bigint AS juice \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece', true)$$) ->> 'id')::bigint AS tea \gset
SELECT atk.val(atk.owner(901), format('SELECT public.set_product_price(%s, 2000)', p)) FROM unnest(ARRAY[:ayran, :juice]) p;
SELECT atk.val(atk.owner(901), format($$SELECT public.update_product(%s, 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece', true, false, false)$$, :tea));

-- the reasons, as the Menu table shows them (every staff login, though only some see the cost itself)
CREATE TEMP TABLE m AS SELECT r FROM jsonb_array_elements(atk.val(atk.staff(901, 5001),
  $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0)$$) -> 'rows') r;
SELECT is((SELECT r -> 'reasons' FROM m WHERE (r ->> 'id')::bigint = :ayran), '["no_cost"]'::jsonb, 'D23 Ayran: no kitchen cost');
SELECT is((SELECT r -> 'reasons' FROM m WHERE (r ->> 'id')::bigint = :juice), '["no_stock"]'::jsonb, 'D23 Juice: none in stock');
SELECT is((SELECT r -> 'reasons' FROM m WHERE (r ->> 'id')::bigint = :tea), '["no_price", "no_cost"]'::jsonb,
  'D23 Tea: no price and no cost, never "switched off" (the owner''s own choice is not a reason)');
SELECT is((SELECT r ->> 'on_sale' FROM m WHERE (r ->> 'id')::bigint = :tea), 'false', 'D23 Tea is not on sale');
SELECT is((SELECT r -> 'reasons' FROM m WHERE (r ->> 'id')::bigint = 5001), '[]'::jsonb, 'D23 the dish with price and cost has no reason');
SELECT is((SELECT r ->> 'on_sale' FROM m WHERE (r ->> 'id')::bigint = 5001), 'true', 'D23 and is on sale');

-- the filter: counted and paged by the database (TABLE READ RULE)
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0, false)$$) ->> 'total')::int,
  (SELECT count(*)::int FROM m WHERE r ->> 'on_sale' = 'false'), 'D23 "Not on sale" counts only those');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(atk.val(atk.staff(901, 5001), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0, true)$$) -> 'rows') r
            WHERE r ->> 'on_sale' <> 'true'), 0, 'D23 "On sale" shows none that is not');
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0, true)$$) ->> 'total')::int
        + (atk.val(atk.staff(901, 5001), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0, false)$$) ->> 'total')::int,
  (atk.val(atk.staff(901, 5001), $$SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0)$$) ->> 'total')::int, 'D23 the two add up to all');

-- the Bill: only what can be sold, for a waiter who may not read costs
SELECT ok(NOT :ayran = ANY(pg_temp.onsale(901)), 'D23 the Bill leaves out Ayran');
SELECT ok(NOT :juice = ANY(pg_temp.onsale(901)), 'D23 the Bill leaves out Juice (none left)');
SELECT ok(NOT :tea = ANY(pg_temp.onsale(901)), 'D23 the Bill leaves out Tea (switched off)');
SELECT ok(5001 = ANY(pg_temp.onsale(901)), 'D23 the Bill shows the dish with a cost');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.list_products_on_sale()', 'NO_PERMISSION', 'D23 a customer');
SELECT atk.refused(atk.anon(), 'SELECT public.list_products_on_sale()', '42501', 'D23 not signed in (not granted to anon)');
-- business isolation: 902 has none of 901's new products (ids repeat across businesses)
SELECT ok(NOT :ayran = ANY(pg_temp.onsale(902))
          OR EXISTS (SELECT 1 FROM public.product WHERE id_business = 902 AND id = :ayran), 'D23 902 sees only its own products');

-- the customer menu leaves out Ayran; Juice stays, as "Sold out"
SELECT ok(NOT EXISTS (SELECT 1 FROM jsonb_array_elements(atk.val(atk.anon(), 'SELECT public.get_menu(901)')) r WHERE (r ->> 'id')::bigint = :ayran),
  'D23 the customer menu leaves out Ayran');
SELECT is((SELECT r ->> 'available' FROM jsonb_array_elements(atk.val(atk.anon(), 'SELECT public.get_menu(901)')) r WHERE (r ->> 'id')::bigint = :juice),
  'false', 'D23 Juice shows as sold out');

-- app orders: refused through the function, and the table refuses it written straight in (DATABASE IS THE GATE)
SELECT atk.refused(atk.cust(atk.c(5)), format($$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":%s,"quantity":1}]', 'takeaway', 5000, NULL)$$, :ayran),
  'COST_MISSING', 'D23 c5 orders Ayran from an old menu');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'D23 allowed: c5 orders the dish with a cost');
SELECT throws_ok(format($$INSERT INTO public.reservation_order_pending SELECT (jsonb_populate_record(NULL::public.reservation_order_pending,
    to_jsonb(o) || jsonb_build_object('id', (SELECT max(id) + 1 FROM public.reservation_order_pending), 'id_product', %s))).*
    FROM public.reservation_order_pending o WHERE id_customer = %L ORDER BY id DESC LIMIT 1$$, :ayran, atk.c(5)),
  '23514', NULL, 'D23 an app order for Ayran written straight into the table');
SELECT is((SELECT count(*)::int FROM public.reservation_order_pending WHERE id_business = 901 AND id_product = :ayran), 0, 'D23 no order for Ayran was saved');

-- once its cost is set, Ayran is on sale everywhere
SELECT atk.val(atk.owner(901), format('SELECT public.set_product_prep_cost(%s, 500)', :ayran));
SELECT ok(:ayran = ANY(pg_temp.onsale(901)), 'D23 with a cost, the Bill shows Ayran');
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(atk.val(atk.anon(), 'SELECT public.get_menu(901)')) r WHERE (r ->> 'id')::bigint = :ayran),
  'D23 and so does the customer menu');
SELECT atk.allowed(atk.cust(atk.c(5)), format($$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":%s,"quantity":1}]', 'takeaway', 5000, NULL)$$, :ayran),
  'D23 allowed: c5 orders Ayran now');

SELECT * FROM finish();
ROLLBACK;
