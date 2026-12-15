-- sql_test/attack/90_my_bill_lines.sql — category MB (0292): get_my_bill says which lines the caller ordered from their own
-- phone, and my_total adds them, for the Bill tab's "Only mine" (owner, 2026-12-12). c1 sits at 901's bill 5000 (table 5,
-- with the cola staff added in _setup); c5 joins the same bill. Each orders from the app and 901 accepts. Each sees only their
-- own lines as theirs, never which other guest ordered a line; a dish the waiter typed in is nobody's; the table's total
-- never changes. Each MB test fails before 0292, when get_my_bill had no "mine" and no my_total.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- c5 sits down at c1's table with its join code
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'MB setup: c5 joins c1''s table');
SELECT is((SELECT (l ->> 'mine')::boolean FROM jsonb_array_elements(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') -> 'lines') l),
  false, 'MB01 the cola the waiter typed in is nobody''s own');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 0::numeric, 'MB01 c1 has ordered nothing yet: 0');

-- c1 orders two dishes, c5 one dish and one cola, from their phones; 901 accepts both orders
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":2}]', 'on_site', NULL, NULL)$$,
  'MB setup: c1 orders two dishes');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1},{"id_product":5000,"quantity":1}]', 'on_site', NULL, NULL)$$,
  'MB setup: c5 orders a dish and a cola');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(1) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'MB setup: 901 accepts c1''s');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'MB setup: 901 accepts c5''s');

SELECT atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') AS b1 \gset
SELECT atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') AS b5 \gset

-- MB02 each guest's own lines, apart from the same dish ordered by the other
SELECT is((SELECT string_agg(l ->> 'id_product' || 'x' || (l ->> 'quantity')::numeric::int || CASE WHEN (l ->> 'mine')::boolean THEN ' mine' ELSE '' END, ', '
             ORDER BY l ->> 'id_product', (l ->> 'mine')::boolean) FROM jsonb_array_elements(:'b1'::jsonb -> 'lines') l),
  '5000x2, 5001x1, 5001x2 mine', 'MB02 c1: their two dishes are theirs; c5''s dish, and both colas (c5''s and the waiter''s, one line for them), are not');
SELECT is((SELECT string_agg(l ->> 'id_product' || 'x' || (l ->> 'quantity')::numeric::int || CASE WHEN (l ->> 'mine')::boolean THEN ' mine' ELSE '' END, ', '
             ORDER BY l ->> 'id_product', (l ->> 'mine')::boolean) FROM jsonb_array_elements(:'b5'::jsonb -> 'lines') l),
  '5000x1, 5000x1 mine, 5001x2, 5001x1 mine', 'MB02 c5: their dish and cola are theirs, apart from the waiter''s cola and c1''s dishes');

-- MB03 what each one's own lines come to; the table's total stays the whole bill's
SELECT is((:'b1'::jsonb ->> 'my_total')::numeric, 30000::numeric, 'MB03 c1''s own: two dishes, 30,000');
SELECT is((:'b5'::jsonb ->> 'my_total')::numeric, 16500::numeric, 'MB03 c5''s own: a dish and a cola, 16,500');
SELECT is((:'b1'::jsonb ->> 'total')::numeric, 48000::numeric, 'MB03 the table''s total is still everything: 48,000');
SELECT is((:'b5'::jsonb ->> 'total')::numeric, (:'b1'::jsonb ->> 'total')::numeric, 'MB03 both see the same table total');
SELECT is((SELECT sum((l ->> 'quantity')::numeric * (l ->> 'price')::numeric) FROM jsonb_array_elements(:'b1'::jsonb -> 'lines') l),
  (:'b1'::jsonb ->> 'total')::numeric, 'MB03 the lines, mine or not, still add up to the total');

-- MB04 nothing says who else ordered a line: only "mine" or not, never another customer's id or nickname
SELECT is((SELECT count(*) FROM jsonb_array_elements(:'b1'::jsonb -> 'lines') l, jsonb_object_keys(l) k
            WHERE k NOT IN ('id_product', 'quantity', 'price', 'mine')), 0::bigint, 'MB04 a line has only its dish, quantity, price and mine');

-- MB05 a cancelled line is nobody's anymore: c1's dishes taken off the bill leave c1 with 0, and the table's total drops
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.cancel_order_line(%s, false, %L)',
  (SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND id_customer = atk.c(1) AND NOT is_deleted LIMIT 1),
  gen_random_uuid()), 'MB setup: staff take c1''s dishes off');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 0::numeric, 'MB05 c1''s own is 0 now');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') -> 'lines') l
            WHERE (l ->> 'mine')::boolean), 0::bigint, 'MB05 and no line is shown as theirs');
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 16500::numeric, 'MB05 c5''s own is unchanged');

-- MB06 another business, or a guest not at this table, sees nothing of it
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(902)'), NULL, 'MB06 c1 has no bill at 902');
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.get_my_bill(901)') ->> 'id_reservation')::bigint, 5001::bigint, 'MB06 c2 sees their own bill only');
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 0::numeric, 'MB06 and nothing of theirs on it');

-- MB07 (0293) each guest's own total takes their share of the bill's discount, in proportion to what they ordered. The
-- bill is now 18,000 (two colas, c5's dish); c5's own is 16,500. Fails on 0292, which gave 16,500 whatever the discount.
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_discount(5000, NULL, 'percent', 10)$$, 'MB setup: 10% off the bill');
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 14850::numeric, 'MB07 10% off the bill is 10% off c5''s own: 14,850');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 0::numeric, 'MB07 c1, with nothing of their own, still 0');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_discount(5000, NULL, 'amount', 5000)$$, 'MB setup: 5,000 off the bill instead');
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') ->> 'final_total')::numeric, 13000::numeric, 'MB07 the bill comes to 13,000');
SELECT is((atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 11916.667::numeric,
  'MB07 c5''s own carries their share, exact (0342): 16,500 of 18,000 takes 4,583.333 of the 5,000 off, 11,916.667');
SELECT ok((atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric
          <= (atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') ->> 'final_total')::numeric, 'MB07 never more than the bill itself');

SELECT * FROM finish();
ROLLBACK;
