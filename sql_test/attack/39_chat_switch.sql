-- sql_test/attack/39_chat_switch.sql — category N33 (0153, CUSTOMER CHAT RULE point 0): a customer turns chat off. Off,
-- they leave every people list, nobody can ask them (CHAT_UNAVAILABLE, the same words as a block), they cannot ask
-- (CHAT_OFF), and the requests waiting for them are declined; chats already accepted stay; on again, they are listed
-- again. Only the customer changes their own switch, and the table refuses an empty one written past the function.
-- c1 sits at 901's table 5 and c2 at its table 6 (901 is a restaurant), both with a nickname.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- every account starts open to chat, and is listed
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.get_my_profile()') ->> 'enable_chat'), 'true', 'N33 every account starts with chat on');
SELECT ok(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)') @> jsonb_build_array(jsonb_build_object('id_join_table', atk.ctx('join_c2')::bigint)),
  'N33 c2 with chat on is in c1''s list');

-- c1 asks c2; c2 turns chat off: the waiting request is declined, and c2 leaves the list
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'N33 setup: c1 asks c2');
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.set_enable_chat(false)') ->> 'declined'), '1', 'N33 turning chat off declines the 1 waiting request');
SELECT is((SELECT status::text FROM public.customer_chat WHERE id_business = 901 AND id_customer_receiver = atk.c(2)), 'declined', 'N33 the request is declined');
SELECT is((SELECT enable_chat FROM public.customer WHERE id = atk.c(2)), false, 'N33 saved on c2''s own row');
SELECT is((SELECT enable_chat FROM public.customer WHERE id = atk.c(1)), true, 'N33 another customer''s switch is untouched');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)') @> jsonb_build_array(jsonb_build_object('id_join_table', atk.ctx('join_c2')::bigint))),
  false, 'N33 c2 with chat off is not in c1''s list');

-- nobody can ask a person whose chat is off, and they cannot ask anyone (nothing saved either way)
DELETE FROM public.customer_chat WHERE id_business = 901;   -- a fresh visit: the declined row no longer stops the request
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'CHAT_UNAVAILABLE',
  'N33 c1 asks c2, whose chat is off: refused with the words of a block');
SELECT atk.refused(atk.cust(atk.c(2)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c1')), 'CHAT_OFF',
  'N33 c2 with chat off asks c1: refused');

-- on again: listed again, and the request works
SELECT atk.allowed(atk.cust(atk.c(2)), 'SELECT public.set_enable_chat(true)', 'N33 c2 turns chat on again');
SELECT ok(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_people_here(901)') @> jsonb_build_array(jsonb_build_object('id_join_table', atk.ctx('join_c2')::bigint)),
  'N33 c2 is listed again');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'N33 c1 asks c2 again');

-- an accepted chat stays when chat is turned off
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.answer_chat(901, %s, true)',
  (SELECT id FROM public.customer_chat WHERE id_business = 901 AND id_customer_receiver = atk.c(2))), 'N33 c2 accepts');
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.set_enable_chat(false)') ->> 'declined'), '0', 'N33 nothing waiting to decline');
SELECT is((SELECT status::text FROM public.customer_chat WHERE id_business = 901 AND id_customer_receiver = atk.c(2)), 'accepted',
  'N33 the accepted chat stays');

-- only a customer, only on or off
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.set_enable_chat(NULL)', 'INVALID_VALUE', 'N33 an empty switch');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.set_enable_chat(false)', 'NO_PERMISSION', 'N33 a staff login');
SELECT atk.refused(atk.anon(), 'SELECT public.set_enable_chat(false)', '42501', 'N33 not signed in');

-- DATABASE IS THE GATE: the table refuses an empty switch written straight in
SELECT throws_ok($$UPDATE public.customer SET enable_chat = NULL WHERE id = '00000000-0000-4000-8000-0000000000c1'$$, '23514', NULL,
  'N33 no switch at all, straight into the table');

-- a deleted and reopened account starts on again
SELECT atk.allowed(atk.cust(atk.c(5)), 'SELECT public.set_enable_chat(false)', 'N33 c5 turns chat off');
SELECT atk.allowed(atk.cust(atk.c(5)), 'SELECT public.delete_customer_account()', 'N33 c5 deletes the account');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.register_customer('Customer c5', 'nick_c5')$$, 'N33 c5 opens a new account');
SELECT is((SELECT enable_chat FROM public.customer WHERE id = atk.c(5)), true, 'N33 the reopened account has chat on');

-- guard: every function that saves a chat request reads the switch, so a future one cannot skip it
SELECT is((SELECT array_agg(p.proname::text ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.prosrc ~ 'INSERT INTO public\.customer_chat\M' AND p.prosrc !~ 'enable_chat'),
          NULL, 'N33 every function that inserts a chat request checks enable_chat');

SELECT * FROM finish();
ROLLBACK;
