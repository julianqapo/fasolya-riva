-- sql_test/attack/61_table_letters.sql — category N34 (0216): two tables may share a number and differ only by their letters
-- (PLACE NUMBER RULE), so every place a customer reads somebody else's table gives its full name, as their own seat does
-- (get_my_seat). c1 sits at 901's table A5 and c2 at its table B5. Before 0216 both read "5".
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT atk.allowed(atk.owner(901), $$SELECT public.update_place(5000, 5, 'A', 'available', false)$$, 'N34 setup: table 5 becomes A5');
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_place(5001, 5, 'B', 'available', false)$$, 'N34 setup: table 6 becomes B5');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_seat()') ->> 'place', 'A5', 'N34 c1''s own seat');

SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)') -> 0 ->> 'table_number', 'B5', 'N34 people here: c2 sits at B5');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_people_here(901)') -> 0 ->> 'table_number', 'A5', 'N34 and c1 at A5');

SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'N34 setup: c1 asks c2 to chat');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'table_number', 'B5', 'N34 chats: c2 sits at B5');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'table_number', 'A5', 'N34 and c1 at A5');

SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.create_gift_wish(901, 5001)', 'N34 setup: c1 wishes for a dish');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_gift_wishes(901)') -> 0 ->> 'table_number', 'A5', 'N34 wishes: the dish goes to A5');
SELECT id AS wish FROM public.reservation_order_pending WHERE id_business = 901 AND is_gift_wish AND status = 'pending' \gset
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.gift_wish(901, %s)', :wish), 'N34 setup: c2 gifts it');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_orders()') -> 'waiting' -> 0 ->> 'gifter_table', 'B5', 'N34 the gift came from B5');

-- a table with letters taken away is its number again, and a bill with no table stays without one
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_place(5001, 6, NULL, 'available', false)$$, 'N34 setup: B5 becomes 6');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)') -> 0 ->> 'table_number', '6', 'N34 no letters: the number alone');
UPDATE public.reservation SET id_place = NULL WHERE id_business = 901 AND id = 5001;
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)') -> 0 -> 'table_number', 'null'::jsonb, 'N34 no table: none is made up');

-- guard: no function a customer can call gives a table's number without its letters (the staff's own lists are not a
-- customer's: fn_customer_login refuses a staff login and the other way round)
SELECT is((SELECT array_agg(p.proname::text ORDER BY p.proname) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.prosrc LIKE '%fn_customer_login%'
              AND regexp_replace(p.prosrc, 'COALESCE\(\w+\.characters, ''''\) \|\| \w+\.number|ORDER BY pl\.number', '', 'g') ~ '\m\w+\.number\M'),
          NULL, 'N34 every customer function names a table with its letters');

SELECT * FROM finish();
ROLLBACK;
