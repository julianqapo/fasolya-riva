-- sql_test/attack/38_wisher_sees_gift.sql — category N32 (0152): list_my_orders tells the wisher their wish was gifted and
-- from which table (GIFT WISH RULE step 4), the table only, never who. c1 sits at 901's table 5 and c2 at its table 6.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.create_gift_wish(901, 5001)', 'N32 setup: c1 wishes for a dish');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 ->> 'gifted')::boolean, false,
  'N32 nobody gave it yet: not gifted');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 ->> 'gifter_table'), NULL,
  'N32 and no giver''s table');

SELECT id AS wish FROM public.reservation_order_pending WHERE id_business = 901 AND is_gift_wish AND status = 'pending' \gset
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.gift_wish(901, %s)', :wish), 'N32 c2 at table 6 gifts it');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 ->> 'gifted')::boolean, true,
  'N32 c1 sees it was gifted');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 ->> 'gifter_table'), '6',
  'N32 and from table 6');
SELECT ok(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()')::text NOT LIKE '%' || atk.c(2)::text || '%',
  'N32 never the giver''s account id');
SELECT ok(NOT (atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 ? 'id_customer_gifter'),
  'N32 no giver field but their table');
-- the giver's own list holds only their own orders: c1's wish is not in it
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_orders()') -> 'waiting', '[]'::jsonb, 'N32 c2 does not see c1''s wish as theirs');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.list_my_orders()', 'NO_PERMISSION', 'N32 a staff login');
SELECT atk.refused(atk.anon(), 'SELECT public.list_my_orders()', '42501', 'N32 not signed in');

SELECT * FROM finish();
ROLLBACK;
