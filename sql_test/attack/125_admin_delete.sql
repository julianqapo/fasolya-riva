-- sql_test/attack/125_admin_delete.sql — deleting an admin, and the one admin kept for good (owner, 2026-12-20, 0391, cloud).
-- An admin deletes another: gone from the list, refused from their next call, their devices forgotten, the row kept for the
-- record; added again, they are on the list again. support@fasolya.com is never switched off or deleted, by any admin, and
-- the table refuses it too. Categories C (who may), F (bad values), R (retry), S (state), T (table rules).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
CREATE FUNCTION pg_temp.adm(p_uid uuid, p_email text, p_age interval DEFAULT '0') RETURNS jsonb LANGUAGE sql AS
  $$ SELECT jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'email', p_email,
       'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now() - p_age)))) $$;
CREATE FUNCTION pg_temp.id(p_email text) RETURNS bigint LANGUAGE sql AS $$ SELECT id FROM public.admin_user WHERE email = p_email $$;
SELECT pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000001', 'support@fasolya.com') AS sup,
       pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000002', 'lana@fasolya.test') AS lana,
       pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000002', 'lana@fasolya.test', '20 minutes') AS lana_old,
       pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000003', 'omar@fasolya.test') AS omar \gset

-- setup, by real steps: support signs in and adds Lana and Omar; each signs in with their code; Lana turns alerts on
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'setup: support signs in');
SELECT atk.allowed(:'sup', format('SELECT public.admin_add_admin(%L, %L)', e, 'runs support at night'), 'setup: support adds ' || e)
  FROM unnest(ARRAY['lana@fasolya.test', 'omar@fasolya.test']) e;
SELECT atk.allowed(:'lana', 'SELECT public.admin_sign_in()', 'setup: Lana signs in');
SELECT atk.allowed(:'omar', 'SELECT public.admin_sign_in()', 'setup: Omar signs in');
SELECT atk.allowed(:'lana', $$SELECT public.admin_save_push_subscription('https://fcm.googleapis.com/fcm/send/lana', 'k', 'a', 'en')$$, 'setup: Lana turns alerts on');

-- S01 the list says which admin is kept for good: support@fasolya.com only
SELECT is((SELECT string_agg((a ->> 'email') || ':' || (a ->> 'kept'), ',' ORDER BY a ->> 'email')
             FROM jsonb_array_elements(atk.val(:'lana', 'SELECT public.admin_list_admins()')) a),
          'lana@fasolya.test:false,omar@fasolya.test:false,support@fasolya.com:true', 'S01 only support@fasolya.com is kept');

-- C01 support@fasolya.com is never switched off or deleted, by any admin; nothing saved
SELECT atk.refused(:'lana', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('support@fasolya.com'), 'take over'), 'ADMIN_KEPT',
  'C01 Lana deletes support@fasolya.com: refused');
SELECT atk.refused(:'lana', format('SELECT public.admin_disable_admin(%s, %L)', pg_temp.id('support@fasolya.com'), 'take over'), 'ADMIN_KEPT',
  'C01 Lana switches support@fasolya.com off: refused');
-- C02 never oneself; an old code; a business login, a customer and a shop PC; nothing saved
SELECT atk.refused(:'lana', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('lana@fasolya.test'), 'leaving'), 'ADMIN_SELF',
  'C02 Lana deletes herself: refused');
SELECT atk.refused(:'sup', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('support@fasolya.com'), 'leaving'), 'ADMIN_SELF',
  'C02 support deletes itself: refused');
SELECT atk.refused(:'lana_old', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('omar@fasolya.test'), 'left'), 'ADMIN_CODE_NEEDED',
  'C02 a code from 20 minutes ago: refused');
SELECT atk.refused(w, format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('omar@fasolya.test'), 'take over'), 'NO_PERMISSION',
  'C02 refused for ' || coalesce(w ->> 'id_staff', w ->> 'login_kind', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[atk.owner_email(901), atk.owner(901), atk.staff(901, 5003), atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
                    atk.cust(atk.c(1))]) w;
SELECT atk.refused(atk.anon(), format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('omar@fasolya.test'), 'take over'), '42501',
  'C02 not signed in: refused');
-- F01 a bad reason, an admin that does not exist
SELECT atk.refused(:'sup', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('omar@fasolya.test'), r), 'INVALID_VALUE', 'F01 reason ' || coalesce(r, 'NULL'))
  FROM (VALUES (NULL), ('x'), ('   '), (repeat('r', 501))) v(r);
SELECT atk.refused(:'sup', $$SELECT public.admin_delete_admin(999999, 'no one')$$, 'NOT_FOUND', 'F01 an admin that does not exist');
SELECT atk.refused(:'sup', $$SELECT public.admin_delete_admin(NULL, 'no one')$$, 'NOT_FOUND', 'F01 no admin');

-- S02 support deletes Lana: refused from her next call, gone from the list, her devices forgotten, kept on admin_action
SELECT atk.allowed(:'sup', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('lana@fasolya.test'), 'left the company'), 'S02 support deletes Lana');
SELECT is((SELECT (disabled_at IS NOT NULL) || ':' || (deleted_at IS NOT NULL) FROM public.admin_user WHERE email = 'lana@fasolya.test'), 'true:true',
  'S02 her row is kept, switched off and deleted');
SELECT atk.refused(:'lana', 'SELECT public.admin_list_admins()', 'NO_PERMISSION', 'S02 Lana is refused at once');
SELECT atk.refused(:'lana', 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'S02 Lana cannot sign in again');
SELECT is((SELECT count(*)::int FROM public.admin_push_subscription WHERE id_admin_user = pg_temp.id('lana@fasolya.test')), 0, 'S02 her devices get no more alerts');
SELECT is((SELECT string_agg(a ->> 'email', ',' ORDER BY a ->> 'email') FROM jsonb_array_elements(atk.val(:'sup', 'SELECT public.admin_list_admins()')) a),
  'omar@fasolya.test,support@fasolya.com', 'S02 Lana is gone from the list');
SELECT is((SELECT count(*)::int FROM public.admin_action WHERE action = 'delete_admin' AND reason = 'left the company'
            AND (details ->> 'id_admin_user')::bigint = pg_temp.id('lana@fasolya.test')), 1, 'S02 its admin_action row');
-- R01 deleted again (a Try again after a lost answer): answered, nothing saved
SELECT atk.refused(:'sup', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('lana@fasolya.test'), 'left the company'), 'ok',
  'R01 deleting Lana again: answered, nothing saved');

-- S03 an admin switched off first, then deleted: it keeps when it was switched off
SELECT atk.allowed(:'sup', format('SELECT public.admin_disable_admin(%s, %L)', pg_temp.id('omar@fasolya.test'), 'on leave'), 'S03 support switches Omar off');
SELECT disabled_at AS omar_off FROM public.admin_user WHERE email = 'omar@fasolya.test' \gset
UPDATE public.admin_user SET disabled_at = disabled_at - interval '1 day', created_at = created_at - interval '1 day' WHERE email = 'omar@fasolya.test';
SELECT atk.allowed(:'sup', format('SELECT public.admin_delete_admin(%s, %L)', pg_temp.id('omar@fasolya.test'), 'not coming back'), 'S03 then deletes him');
SELECT is((SELECT (disabled_at = :'omar_off'::timestamptz - interval '1 day') || ':' || (deleted_at IS NOT NULL) FROM public.admin_user WHERE email = 'omar@fasolya.test'),
  'true:true', 'S03 deleted, and switched off since the day before');

-- S04 Lana added again: on the list again, and she signs in again with a new code
SELECT atk.allowed(:'sup', $$SELECT public.admin_add_admin('lana@fasolya.test', 'came back')$$, 'S04 support adds Lana again');
SELECT is((SELECT count(*)::int FROM public.admin_user WHERE email = 'lana@fasolya.test' AND disabled_at IS NULL AND deleted_at IS NULL AND id_auth_user IS NULL), 1,
  'S04 Lana is on again, waiting for her sign-in');
SELECT atk.allowed(:'lana', 'SELECT public.admin_sign_in()', 'S04 Lana signs in again');
SELECT ok(atk.val(:'sup', 'SELECT public.admin_list_admins()') @> '[{"email": "lana@fasolya.test"}]', 'S04 she is on the list again');
SELECT is((SELECT string_agg(action, ',' ORDER BY id) FROM public.admin_action),
  'add_admin,add_admin,delete_admin,disable_admin,delete_admin,add_admin', 'S04 every change has its one admin_action row, in order');

-- T01 the table holds the rules by itself, past the functions
SELECT throws_ok($$UPDATE public.admin_user SET disabled_at = now() WHERE email = 'support@fasolya.com'$$, '23514', NULL,
  'T01 support@fasolya.com switched off straight in the table: refused');
SELECT throws_ok($$UPDATE public.admin_user SET disabled_at = now(), deleted_at = now() WHERE email = 'support@fasolya.com'$$, '23514', NULL,
  'T01 support@fasolya.com deleted straight in the table: refused');
SELECT throws_ok($$UPDATE public.admin_user SET deleted_at = now() WHERE email = 'lana@fasolya.test'$$, '23514', NULL,
  'T01 deleted but not switched off: refused');
SELECT throws_ok($$UPDATE public.admin_user SET disabled_at = created_at, deleted_at = created_at - interval '1 day' WHERE email = 'lana@fasolya.test'$$, '23514', NULL,
  'T01 deleted before it was added: refused');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, action, reason) VALUES (1, 'erase_admin', 'not a real action')$$, '23514', NULL,
  'T01 an action the record does not know: refused');

SELECT * FROM finish();
ROLLBACK;
