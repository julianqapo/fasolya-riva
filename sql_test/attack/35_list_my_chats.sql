-- sql_test/attack/35_list_my_chats.sql — category N29 (0149): a seated customer's chats, with the other person only as the
-- people list shows them (nickname, table, join number). c1 sits at 901's table 5 and c2 at its table 6 (901 is a
-- restaurant); c3 sits at 902 (a clinic); c5 sits nowhere.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)'), '[]'::jsonb, 'N29 allowed: no chat yet, an empty list');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'N29 c1 asks c2 to chat');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'nickname'), 'nick_c2', 'N29 c1 sees c2''s nickname');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'table_number'), '6', 'N29 and table');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'asked_by_me')::boolean, true, 'N29 and that c1 asked');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'status'), 'requested', 'N29 waiting for an answer');
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'nickname'), 'nick_c1', 'N29 c2 sees who asked');
SELECT is((atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_chats(901)') -> 0 ->> 'asked_by_me')::boolean, false, 'N29 and that it was not them');
SELECT ok(NOT (atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)') -> 0 ? 'id_customer'), 'N29 never the other customer''s id');

SELECT atk.refused(atk.cust(atk.c(5)), 'SELECT public.list_my_chats(901)', 'NOT_SEATED', 'N29 c5 sits nowhere');
SELECT atk.refused(atk.cust(atk.c(3)), 'SELECT public.list_my_chats(901)', 'NOT_SEATED', 'N29 c3 (seated at another business) reads 901''s chats');
SELECT atk.refused(atk.cust(atk.c(3)), 'SELECT public.list_my_chats(902)', 'CHAT_UNAVAILABLE', 'N29 no chat at a clinic');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.list_my_chats(901)', 'NO_PERMISSION', 'N29 a staff login');
SELECT atk.refused(atk.anon(), 'SELECT public.list_my_chats(901)', '42501', 'N29 not signed in');

-- the chat ends when either person leaves: it is gone from the list
SELECT atk.allowed(atk.cust(atk.c(2)), 'SELECT public.leave_table(901)', 'N29 c2 leaves the table');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_chats(901)'), '[]'::jsonb, 'N29 c1''s chat with c2 is gone');

SELECT * FROM finish();
ROLLBACK;
