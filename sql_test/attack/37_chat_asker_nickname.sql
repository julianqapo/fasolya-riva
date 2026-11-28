-- sql_test/attack/37_chat_asker_nickname.sql — category N31 (0151): request_chat refuses an asker with no nickname. Before
-- 0151 the request was saved but the other person never saw it (list_my_chats shows only people with a nickname), and
-- CHAT_EXISTS stopped the asker from asking again. c1 sits at 901's table 5 and c2 at its table 6 (901 is a restaurant).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- c1 removes their nickname through the app's own function
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.update_my_profile('Customer c1', '', NULL, 'system')$$, 'N31 setup: c1 removes their nickname');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'NICKNAME_REQUIRED',
  'N31 c1 without a nickname asks c2: refused, nothing saved');
SELECT is((SELECT count(*) FROM public.customer_chat WHERE id_business = 901), 0::bigint, 'N31 no chat row was saved');

-- with a nickname again, the same request works, and c2 sees it
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.update_my_profile('Customer c1', 'nick_c1', NULL, 'system')$$, 'N31 c1 sets a nickname');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'N31 c1 with a nickname asks c2');
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'nickname'), 'nick_c1', 'N31 c2 sees the request');

SELECT * FROM finish();
ROLLBACK;
