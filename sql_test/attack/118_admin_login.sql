-- sql_test/attack/118_admin_login.sql — the admin login and the first admin functions (ADMIN LOGIN RULE, 0379, cloud).
-- The first admin is support@fasolya.com, not signed in; its first email-code login links it. Only an admin's email login
-- reads; a change needs a code from the last 10 minutes. Every business login (owner, staff, shop PC, customer) is refused.
-- An admin adds and switches off admins (never themself), adds and removes alert addresses, and turns notifications on and
-- off on their devices; every change leaves an admin_action row, and a change that is already so saves nothing.
-- Categories C (who may), F (bad values), R (retry), S (state).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
-- an admin's Supabase login: its id, its email, and the email code typed p_age ago (p_method 'password': Supabase's own sign-up)
CREATE FUNCTION pg_temp.adm(p_uid uuid, p_email text, p_age interval DEFAULT '0', p_method text DEFAULT 'otp') RETURNS jsonb LANGUAGE sql AS
  $$ SELECT jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'email', p_email,
       'amr', jsonb_build_array(jsonb_build_object('method', p_method, 'timestamp', extract(epoch FROM now() - p_age)))) $$;
SELECT pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000001', 'support@fasolya.com') AS sup,
       pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000001', 'support@fasolya.com', '20 minutes') AS sup_old,
       pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000002', 'lana@fasolya.test') AS lana,
       pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000009', 'support@fasolya.com') AS other_sup \gset

-- S01 the first admin, written by 0379: support@fasolya.com, not signed in yet, not switched off
SELECT is((SELECT count(*) FROM public.admin_user WHERE email = 'support@fasolya.com' AND id_auth_user IS NULL AND disabled_at IS NULL)::int, 1,
  'S01 the first admin is support@fasolya.com, waiting for its first sign-in');

-- C01 before it signs in, no admin function opens for anyone, the first admin's own login included (only admin_sign_in links it)
SELECT atk.refused(:'sup', 'SELECT public.admin_list_admins()', 'NO_PERMISSION', 'C01 not signed in yet: the list is refused');
-- C02 a password login with the same email proves no mailbox (Supabase's own sign-up): refused, nothing linked
SELECT atk.refused(pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000001', 'support@fasolya.com', '0', 'password'), 'SELECT public.admin_sign_in()',
  'EMAIL_LOGIN_NEEDED', 'C02 a password login with the admin''s email: refused, not linked');
-- C03 a login with no email or another email: no admin
SELECT atk.refused(pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000003', 'nobody@fasolya.test'), 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'C03 an email that is no admin''s: refused');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'C03 a customer: refused');
SELECT atk.refused(atk.owner_email(901), 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'C03 a business owner''s email login: refused');
SELECT atk.refused(atk.owner(901), 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'C03 a POS login: refused');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'C03 a shop PC: refused');
SELECT atk.refused(atk.anon(), 'SELECT public.admin_sign_in()', '42501', 'C03 not signed in: refused');

-- S02 the first sign-in with the email's code links the login; signing in again answers the same admin and changes nothing
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'S02 support@fasolya.com signs in with its code');
SELECT is((SELECT id_auth_user FROM public.admin_user WHERE email = 'support@fasolya.com'), 'aaaaaaaa-0000-4000-8000-000000000001'::uuid,
  'S02 the login is linked to the first admin');
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'S02 signing in again');
-- C04 another login with the same email (an account made again) cannot take a row already linked
SELECT atk.refused(:'other_sup', 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'C04 a second login with a linked admin''s email: refused');
-- C05 reading needs the email login, at any age; a change needs a code from the last 10 minutes
SELECT atk.allowed(:'sup_old', 'SELECT public.admin_list_admins()', 'C05 an admin signed in 20 minutes ago reads the admins');
SELECT atk.refused(:'sup_old', $$SELECT public.admin_add_admin('lana@fasolya.test', 'runs support at night')$$, 'ADMIN_CODE_NEEDED',
  'C05 a change with a code from 20 minutes ago: refused, nothing saved');
SELECT atk.refused(:'sup_old', $$SELECT public.admin_add_alert_email('ops@fasolya.test', 'the night phone')$$, 'ADMIN_CODE_NEEDED',
  'C05 an alert address with an old code: refused');
SELECT atk.refused(pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000001', 'support@fasolya.com', '0', 'password'), 'SELECT public.admin_list_admins()',
  'EMAIL_LOGIN_NEEDED', 'C05 the linked login, signed in with a password: refused');
SELECT atk.refused(jsonb_build_object('sub', 'aaaaaaaa-0000-4000-8000-000000000001', 'role', 'authenticated',
  'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', 'soon'))),
  $$SELECT public.admin_add_admin('lana@fasolya.test', 'runs support at night')$$, 'ADMIN_CODE_NEEDED', 'C05 a code time that is no number: refused');

-- F01 bad emails and reasons: refused, nothing saved
SELECT atk.refused(:'sup', format('SELECT public.admin_add_admin(%L, %L)', e, r), 'INVALID_VALUE', format('F01 add admin %s / %s', e, r))
  FROM (VALUES (NULL, 'a good reason'), ('', 'a good reason'), ('no-at-sign', 'a good reason'), ('a@b', 'a good reason'),
               ('two@@x.com', 'a good reason'), (repeat('a', 250) || '@x.com', 'a good reason'), ('lana@fasolya.test', NULL),
               ('lana@fasolya.test', '  x '), ('lana@fasolya.test', repeat('r', 501))) v(e, r);
SELECT atk.refused(:'sup', format('SELECT public.admin_add_alert_email(%L, %L)', e, 'a good reason'), 'INVALID_VALUE', 'F01 alert address ' || coalesce(e, 'NULL'))
  FROM (VALUES (NULL), ('no-at-sign'), ('a b@x.com')) v(e);

-- S03 adding an admin: saved lower case, with its admin_action row; adding again answers "already" and saves nothing
SELECT atk.allowed(:'sup', $$SELECT public.admin_add_admin('  Lana@Fasolya.TEST ', 'runs support at night')$$, 'S03 support adds Lana');
SELECT is((SELECT count(*) FROM public.admin_user WHERE email = 'lana@fasolya.test' AND id_auth_user IS NULL AND disabled_at IS NULL)::int, 1,
  'S03 Lana is an admin, saved lower case, not signed in yet');
SELECT is((SELECT count(*) FROM public.admin_action a JOIN public.admin_user u ON u.id = a.id_admin_user
            WHERE a.action = 'add_admin' AND u.email = 'support@fasolya.com' AND a.reason = 'runs support at night'
              AND (a.details ->> 'id_admin_user')::bigint = (SELECT id FROM public.admin_user WHERE email = 'lana@fasolya.test'))::int, 1,
  'S03 its admin_action row: who, what, why');
SELECT atk.refused(:'sup', $$SELECT public.admin_add_admin('lana@fasolya.test', 'runs support at night')$$, 'ok',
  'R01 adding Lana again (a Try again): answered, nothing saved');
SELECT is((SELECT count(*) FROM public.admin_action WHERE action = 'add_admin')::int, 1, 'R01 one admin_action row only');

-- S04 Lana signs in with her code and works
SELECT atk.allowed(:'lana', 'SELECT public.admin_sign_in()', 'S04 Lana signs in');
SELECT atk.allowed(:'lana', 'SELECT public.admin_list_admins()', 'S04 Lana reads the admins');

-- C06 never oneself; an admin that does not exist; a short reason
SELECT atk.refused(:'sup', format('SELECT public.admin_disable_admin(%s, %L)', (SELECT id FROM public.admin_user WHERE email = 'support@fasolya.com'), 'leaving'),
  'ADMIN_SELF', 'C06 switching oneself off: refused');
SELECT atk.refused(:'sup', $$SELECT public.admin_disable_admin(999999, 'no one')$$, 'NOT_FOUND', 'C06 an admin that does not exist');
SELECT atk.refused(:'sup', format('SELECT public.admin_disable_admin(%s, %L)', (SELECT id FROM public.admin_user WHERE email = 'lana@fasolya.test'), 'x'),
  'INVALID_VALUE', 'C06 a reason of one letter');
SELECT atk.refused(:'sup_old', format('SELECT public.admin_disable_admin(%s, %L)', (SELECT id FROM public.admin_user WHERE email = 'lana@fasolya.test'), 'left'),
  'ADMIN_CODE_NEEDED', 'C06 an old code');

-- S05 Lana turns notifications on; another admin's device is moved to her; she removes only her own
SELECT atk.allowed(:'sup', $$SELECT public.admin_save_push_subscription('https://fcm.googleapis.com/fcm/send/sup', 'k', 'a', 'en')$$, 'S05 support turns push on');
SELECT atk.allowed(:'lana', $$SELECT public.admin_save_push_subscription('https://fcm.googleapis.com/fcm/send/lana', 'k', 'a', 'ar')$$, 'S05 Lana turns push on');
SELECT atk.refused(:'sup', format('SELECT public.admin_save_push_subscription(%L, %L, %L, %L)', e, k, s, l), 'INVALID_VALUE', 'F02 push ' || coalesce(l, 'NULL'))
  FROM (VALUES ('', 'k', 'a', 'en'), ('https://fcm.googleapis.com/fcm/send/x', NULL, 'a', 'en'), ('https://fcm.googleapis.com/fcm/send/x', 'k', 'a', 'fr'),
               ('https://fcm.googleapis.com/fcm/send/x', 'k', 'a', NULL), (repeat('e', 2001), 'k', 'a', 'en'), ('https://fcm.googleapis.com/fcm/send/x', repeat('k', 201), 'a', 'en')) v(e, k, s, l);
SELECT atk.refused(:'sup', $$SELECT public.admin_save_push_subscription('https://fcm.googleapis.com.evil.example/x', 'k', 'a', 'en')$$, 'PUSH_UNSUPPORTED',
  'F02 push to an address of no push service (0394)');
SELECT is(atk.run(:'lana', $$SELECT public.admin_remove_push_subscription('https://fcm.googleapis.com/fcm/send/sup')$$), 'ok', 'S05 Lana tries to remove support''s device');
SELECT is((SELECT count(*) FROM public.admin_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/sup')::int, 1, 'S05 support''s device is still there');
SELECT atk.allowed(:'sup', $$SELECT public.admin_save_push_subscription('https://fcm.googleapis.com/fcm/send/lana', 'k2', 'a2', 'en')$$, 'S05 support signs in on Lana''s laptop');
SELECT is((SELECT u.email FROM public.admin_push_subscription p JOIN public.admin_user u ON u.id = p.id_admin_user WHERE p.endpoint = 'https://fcm.googleapis.com/fcm/send/lana'),
  'support@fasolya.com', 'S05 that device now alerts support, not Lana');
SELECT atk.allowed(:'lana', $$SELECT public.admin_save_push_subscription('https://fcm.googleapis.com/fcm/send/lana2', 'k', 'a', 'ar')$$, 'S05 Lana on her phone');

-- S06 support switches Lana off: her devices are forgotten, she is refused from her next call, and it is kept on admin_action
SELECT atk.allowed(:'sup', format('SELECT public.admin_disable_admin(%s, %L)', (SELECT id FROM public.admin_user WHERE email = 'lana@fasolya.test'), 'left the company'),
  'S06 support switches Lana off');
SELECT is((SELECT count(*) FROM public.admin_user WHERE email = 'lana@fasolya.test' AND disabled_at IS NOT NULL)::int, 1, 'S06 Lana is switched off');
SELECT is((SELECT count(*) FROM public.admin_push_subscription p JOIN public.admin_user u ON u.id = p.id_admin_user WHERE u.email = 'lana@fasolya.test')::int, 0,
  'S06 Lana''s devices get no more alerts');
SELECT is((SELECT count(*) FROM public.admin_action WHERE action = 'disable_admin' AND reason = 'left the company')::int, 1, 'S06 its admin_action row');
SELECT atk.refused(:'lana', 'SELECT public.admin_list_admins()', 'NO_PERMISSION', 'S06 Lana is refused');
SELECT atk.refused(:'lana', 'SELECT public.admin_sign_in()', 'NO_PERMISSION', 'S06 Lana cannot sign in again');
SELECT atk.refused(:'lana', format('SELECT public.admin_disable_admin(%s, %L)', (SELECT id FROM public.admin_user WHERE email = 'support@fasolya.com'), 'revenge'),
  'NO_PERMISSION', 'S06 Lana cannot switch support off');
SELECT atk.refused(:'sup', format('SELECT public.admin_disable_admin(%s, %L)', (SELECT id FROM public.admin_user WHERE email = 'lana@fasolya.test'), 'left the company'),
  'ok', 'R02 switching Lana off again: answered, nothing saved');

-- S07 added again, Lana signs in again with a new code (her old link was emptied, so a new account for her email works too)
SELECT atk.allowed(:'sup', $$SELECT public.admin_add_admin('lana@fasolya.test', 'came back')$$, 'S07 support adds Lana again');
SELECT is((SELECT count(*) FROM public.admin_user WHERE email = 'lana@fasolya.test' AND disabled_at IS NULL AND id_auth_user IS NULL)::int, 1,
  'S07 Lana is on again, waiting for her sign-in');
SELECT atk.refused(:'lana', 'SELECT public.admin_list_admins()', 'NO_PERMISSION', 'S07 her old login does nothing before she signs in');
SELECT atk.allowed(pg_temp.adm('aaaaaaaa-0000-4000-8000-000000000022', 'lana@fasolya.test'), 'SELECT public.admin_sign_in()', 'S07 she signs in with a new account');
SELECT is((SELECT id_auth_user FROM public.admin_user WHERE email = 'lana@fasolya.test'), 'aaaaaaaa-0000-4000-8000-000000000022'::uuid, 'S07 linked to it');

-- S08 alert addresses: add (lower case), again "already", list, remove, again "already", unknown, added again after removal
SELECT atk.allowed(:'sup', $$SELECT public.admin_add_alert_email('Ops@Fasolya.test', 'the night phone')$$, 'S08 support adds an alert address');
SELECT atk.refused(:'sup', $$SELECT public.admin_add_alert_email('ops@fasolya.test', 'the night phone')$$, 'ok', 'R03 the same address again: nothing saved');
SELECT is((SELECT count(*) FROM public.admin_alert_email WHERE email = 'ops@fasolya.test' AND removed_at IS NULL)::int, 1, 'S08 saved once, lower case');
SELECT is(atk.run(:'sup', 'SELECT public.admin_list_alert_emails()'), 'ok', 'S08 the list is read');
SELECT atk.refused(:'sup', $$SELECT public.admin_remove_alert_email(999999, 'no such')$$, 'NOT_FOUND', 'S08 an address that does not exist');
SELECT atk.refused(:'sup_old', format('SELECT public.admin_remove_alert_email(%s, %L)', (SELECT id FROM public.admin_alert_email WHERE email = 'ops@fasolya.test'), 'phone lost'),
  'ADMIN_CODE_NEEDED', 'S08 removing with an old code');
SELECT atk.allowed(:'sup', format('SELECT public.admin_remove_alert_email(%s, %L)', (SELECT id FROM public.admin_alert_email WHERE email = 'ops@fasolya.test'), 'phone lost'),
  'S08 support removes it');
SELECT is((SELECT count(*) FROM public.admin_alert_email e JOIN public.admin_user u ON u.id = e.id_admin_user_removed
            WHERE e.email = 'ops@fasolya.test' AND e.removed_at IS NOT NULL AND u.email = 'support@fasolya.com')::int, 1, 'S08 kept, with who removed it');
SELECT atk.refused(:'sup', format('SELECT public.admin_remove_alert_email(%s, %L)', (SELECT id FROM public.admin_alert_email WHERE email = 'ops@fasolya.test'), 'phone lost'),
  'ok', 'R04 removing it again: nothing saved');
SELECT atk.allowed(:'sup', $$SELECT public.admin_add_alert_email('ops@fasolya.test', 'new phone')$$, 'S08 the address added again');
SELECT is((SELECT count(*) FROM public.admin_alert_email WHERE email = 'ops@fasolya.test')::int, 2, 'S08 a new row; the old one keeps its history');
SELECT is((SELECT string_agg(action, ',' ORDER BY id) FROM public.admin_action),
  'add_admin,disable_admin,add_admin,add_alert_email,remove_alert_email,add_alert_email', 'S08 every change has its one admin_action row, in order');

-- C07 a business login, with real ids, is refused by every admin change, and nothing is saved
SELECT atk.refused(w, format('SELECT public.admin_disable_admin(%s, %L)', (SELECT id FROM public.admin_user WHERE email = 'support@fasolya.com'), 'take over'),
  'NO_PERMISSION', 'C07 refused for ' || coalesce(w ->> 'id_staff', w ->> 'login_kind', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[atk.owner_email(901), atk.owner(901), atk.staff(901, 5003), atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
                    atk.cust(atk.c(1)), :'other_sup'::jsonb]) w;

-- P01 every admin_ function a login may call starts with fn_admin_login, but admin_sign_in, which links the login (ADMIN
-- LOGIN RULE point 3); the ones no login may call (the backup workflow's report, the alert sender's: P03) have no login to check
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.proname LIKE 'admin\_%' AND p.proname <> 'admin_sign_in'
              AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
              AND p.prosrc !~ 'public\.fn_admin_login\('), NULL, 'P01 every admin function checks the admin first');
-- P02 every admin function that changes a table asks for a fresh code (fn_admin_login(true)), but the device ones
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.proname LIKE 'admin\_%' AND p.prosrc ~ 'INSERT INTO public\.admin_action'
              AND p.prosrc !~ 'fn_admin_login\(true\)'), NULL, 'P02 every change that is kept on admin_action needs a fresh code');
-- P03 the internal helpers, and what only the backup workflow calls (0383), are granted to nobody
SELECT ok(NOT has_function_privilege(r, f, 'EXECUTE'), format('P03 %s cannot run %s', r, f))
  FROM unnest(ARRAY['public.fn_admin_login(boolean)', 'public.fn_admin_text_ok(text,text)', 'public.admin_record_backup(text,text,bigint)',
                    'public.admin_alert_batch(integer)', 'public.admin_alert_done(bigint,boolean,boolean,text[])']) f,
       unnest(ARRAY['anon', 'authenticated', 'fasolya_local_server']) r;

SELECT * FROM finish();
ROLLBACK;
