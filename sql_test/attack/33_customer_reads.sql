-- sql_test/attack/33_customer_reads.sql — category N27 (0147): what the customer app reads. Each customer sees only their
-- own seat, orders and visits; places show their public name and base currency; nobody reads another customer's bills,
-- and staff, servers and visitors who are not signed in get nothing. c1 sits at 901's table 5 (bill 5000), c2 at 901's
-- table 6 (bill 5001), c3 at 902's table 5; c5 sits nowhere (until it joins a new bill below).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- get_my_seat: where I sit now
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_seat()') ->> 'place'), '5', 'N27 allowed: c1 sits at table 5');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_seat()') ->> 'id_business')::bigint, 901::bigint, 'N27 at business 901');
SELECT is((atk.val(atk.cust(atk.c(3)), 'SELECT public.get_my_seat()') ->> 'id_business')::bigint, 902::bigint, 'N27 c3 sees only their own seat, at 902');
SELECT is(atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_seat()'), NULL, 'N27 c5 sits nowhere: NULL');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.get_my_seat()', 'NO_PERMISSION', 'N27 a staff login reads a seat');
SELECT atk.refused(atk.anon(), 'SELECT public.get_my_seat()', '42501', 'N27 not signed in reads a seat');

-- get_my_bill: the table's name and since when
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') ->> 'place'), '5', 'N27 get_my_bill gives the table');
SELECT ok((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') ->> 'since') IS NOT NULL, 'N27 and when c1 sat down');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(902)'), NULL, 'N27 c1 has no bill at 902: NULL, never c3''s');

-- get_business: the base currency, also before signing in
SELECT is((atk.val(atk.anon(), $$SELECT public.get_business('atk-rest')$$) -> 'currency' ->> 'code'), 'IQD', 'N27 a visitor sees the base currency');
SELECT is((atk.val(atk.anon(), $$SELECT public.get_business('atk-rest')$$) -> 'currency') ? 'decimal_places', false,
  'N27 with no decimal places: money is a plain number (MONEY IS A NUMBER RULE, 0244)');

-- get_menu: the description written by the owner
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_product_description(5001, '{"en":"With rice"}')$$, 'N27 the owner writes a description');
SELECT is((SELECT (d -> 'description') FROM jsonb_array_elements(atk.val(atk.cust(atk.c(5)), 'SELECT public.get_menu(901)')) d
            WHERE (d ->> 'id')::bigint = 5001), '{"en":"With rice"}'::jsonb, 'N27 a customer reads it under the dish');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.cust(atk.c(5)), 'SELECT public.get_menu(902)')) d
            WHERE d ->> 'description' = '{"en":"With rice"}'), 0::bigint, 'N27 902''s dish 5001 does not show 901''s description');

-- list_my_orders: the dish and price of each waiting line, and the place
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":2}]', 'on_site', NULL, NULL)$$,
  'N27 c1 orders at the table');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 -> 'product' ->> 'en'), 'Dish', 'N27 the waiting line names its dish');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 ->> 'price_shown')::numeric, 15000::numeric, 'N27 with the price shown');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'businesses' -> 0 ->> 'id')::bigint, 901::bigint, 'N27 and the place it is at');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_orders()') -> 'waiting'), 0, 'N27 c2 never sees c1''s order');

-- list_my_orders (0189): an accepted order keeps each dish's note for the kitchen. c5 orders the same dish twice, once
-- "no onions" and once plain, as a takeaway; after 901 approves it, c5 still sees the note on the right line, nobody else does.
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000189', 901,
  '[{"id_product":5001,"quantity":2,"note":"no onions"},{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$, 'N27 setup: c5 orders a takeaway with a note');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'N27 setup: 901 accepts it');
SELECT is((SELECT l ->> 'note' FROM jsonb_array_elements(atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_orders()') -> 'tracking' -> 0 -> 'lines') l
            WHERE (l ->> 'quantity')::numeric = 2), 'no onions', 'N27 allowed: the accepted dish still shows "no onions"');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_orders()') -> 'tracking' -> 0 -> 'lines'), 2,
  'N27 the plain dish stays its own line, never merged into the noted one');
-- (0215) the accepted order says which waiting order it was, so the app keeps showing the same one. Fails on 0214.
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_orders()') -> 'tracking' -> 0 ->> 'order_group')::uuid,
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND id_business = 901 ORDER BY id DESC LIMIT 1),
  'N27 allowed: the accepted order names the waiting order it was');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_orders()') -> 'tracking'), 0, 'N27 c2 never sees c5''s accepted order');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(3)), 'SELECT public.list_my_orders()') -> 'tracking'), 0, 'N27 nor does c3 at another business');

-- list_my_visits: only closed bills I was on, newest first, 20 a page. c5 sits at a new, empty bill (5100) at a new table 9, and it closes.
INSERT INTO public.place (id, id_business, number) VALUES (5100, 901, 9);
INSERT INTO public.reservation (id, id_business, order_type, id_place) VALUES (5100, 901, 'on_site', 5100);
INSERT INTO public.join_table (id_business, id_customer, id_reservation) VALUES (901, atk.c(5), 5100);
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_visits(0)') -> 'visits'), 0, 'N27 an open bill is not a visit yet');
UPDATE public.join_table SET is_discharged = true, discharged_at = now() WHERE id_business = 901 AND id_reservation = 5100;
UPDATE public.reservation SET is_discharged = true, discharged_at = now() WHERE id_business = 901 AND id = 5100;
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_visits(0)') -> 'visits'), 1, 'N27 allowed: the closed bill c5 sat at is a visit');
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_visits(0)') -> 'visits' -> 0 ->> 'place'), '9', 'N27 at table 9');
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_visits(0)') -> 'visits' -> 0 ->> 'slug'), 'atk-rest', 'N27 at 901');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_visits(0)') -> 'visits'), 0, 'N27 c2 (another table, same place) never sees c5''s visit');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(3)), 'SELECT public.list_my_visits(0)') -> 'visits'), 0, 'N27 c3 (another business) never sees it');
SELECT ok(NOT (atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_visits(0)') -> 'visits' -> 0 ? 'profit'), 'N27 never the profit');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.list_my_visits(%s)', o), 'INVALID_VALUE', 'N27 list_my_visits(' || o || ')')
  FROM unnest(ARRAY['-1', '10001', 'NULL']) o;
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.list_my_visits(0)', 'NO_PERMISSION', 'N27 a staff login reads visits');
SELECT atk.refused(atk.anon(), 'SELECT public.list_my_visits(0)', '42501', 'N27 not signed in reads visits');

SELECT * FROM finish();
ROLLBACK;
