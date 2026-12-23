-- sql_test/attack/117_admin_tables.sql — the admin app's tables (ADMIN TABLE RULE, 0378, cloud) and the shop PC's version
-- (business_sync.server_version, 0376; report_server_version, 0377). The admin tables are named admin_, cloud only, and no
-- login has any right on them: every kind of login is refused at the table, and each table refuses a bad row written
-- straight into it (DATABASE IS THE GATE). Only the business's active shop PC reports its version, in both modes, only as
-- x.y.z. Categories A (another business's PC), C (who may report), D (direct writes), F (bad values), P (catalog guards).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc, atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901') AS sync,
       atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead') AS old_pc \gset
CREATE TEMP TABLE admin_tables(name) AS VALUES ('admin_user'), ('admin_action'), ('admin_backup_run'), ('admin_alert'),
  ('admin_alert_email'), ('admin_push_subscription');

-- AD01 the six admin tables exist, and every table named admin_ is one of them (a new one is added here with its tests)
SELECT is((SELECT count(*) FROM admin_tables a JOIN pg_class c ON c.relname = a.name AND c.relnamespace = 'public'::regnamespace
             AND c.relkind = 'r')::int, 6, 'AD01 the six admin tables exist');
SELECT is((SELECT string_agg(c.relname, ', ' ORDER BY c.relname) FROM pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relname LIKE 'admin\_%'
              AND c.relname NOT IN (SELECT name FROM admin_tables)), NULL, 'AD01 no other admin_ table without its tests');

-- AD02 ADMIN TABLE RULE point 1: a table with a column pointing to an admin is named admin_
SELECT is((SELECT string_agg(DISTINCT c.table_name, ', ') FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.column_name LIKE 'id\_admin\_user%' AND c.table_name NOT LIKE 'admin\_%'), NULL,
  'AD02 every table pointing to an admin is named admin_');

-- AD03 ADMIN TABLE RULE point 3, from the catalog: RLS on, no policy, and no right for any login or for the sync account
SELECT ok(c.relrowsecurity, 'AD03 RLS is on for ' || c.relname) FROM pg_class c
 WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relname LIKE 'admin\_%' ORDER BY c.relname;
SELECT is((SELECT count(*) FROM pg_policies WHERE schemaname = 'public' AND tablename LIKE 'admin\_%')::int, 0, 'AD03 no policy on any admin table');
SELECT is((SELECT string_agg(c.relname || ' ' || r.rolname || ' ' || p.priv, ', ')
             FROM pg_class c CROSS JOIN pg_roles r CROSS JOIN unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p(priv)
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relname LIKE 'admin\_%'
              AND r.rolname IN ('anon', 'authenticated', 'fasolya_local_server', 'fasolya_login', 'fasolya_billing', 'fasolya_payments', 'fasolya_sync_apply')
              AND has_table_privilege(r.oid, c.oid, p.priv)), NULL, 'AD03 no login, server, billing, payment or sync role has a right on an admin table');
SELECT is((SELECT string_agg(c.relname, ', ') FROM pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relname LIKE 'admin\_%'
              AND has_table_privilege('fasolya_api', c.oid, 'DELETE')), 'admin_push_subscription',
  'AD03 the function owner may delete only admin_push_subscription rows (SOFT-DELETE RULE)');

-- AD04 every kind of login is refused at every admin table: read, write, change, delete; and nothing is saved
SELECT atk.refused(r, format(q, t.name), '42501', 'AD04 refused: ' || k || ' on ' || t.name || ' (' || coalesce(r ->> 'id_staff', r ->> 'login_kind', r ->> 'role') || ')')
  FROM admin_tables t,
       (VALUES (atk.owner_email(901)), (atk.staff(901, 5003)), (atk.cust(atk.c(1))), (atk.anon()), (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'))) v(r),
       (VALUES ('read', 'SELECT * FROM public.%I'), ('write', 'INSERT INTO public.%I DEFAULT VALUES'),
               ('change', 'UPDATE public.%I SET id = id'), ('delete', 'DELETE FROM public.%I')) w(k, q);

-- rows for the table rules below, written as the migration login, past every function (none exists yet)
INSERT INTO public.admin_user (id, id_auth_user, email) VALUES (1000, 'aaaaaaaa-0000-4000-8000-000000000001', 'admin@fasolya.test');

-- AD05 admin_user refuses a bad row
SELECT throws_ok($$INSERT INTO public.admin_user (id_auth_user, email) VALUES (gen_random_uuid(), 'Admin@Fasolya.test')$$, '23514', NULL, 'AD05 upper-case email');
SELECT throws_ok($$INSERT INTO public.admin_user (id_auth_user, email) VALUES (gen_random_uuid(), 'not an email')$$, '23514', NULL, 'AD05 not an email');
SELECT throws_ok($$INSERT INTO public.admin_user (id_auth_user, email) VALUES (gen_random_uuid(), repeat('a', 250) || '@x.io')$$, '23514', NULL, 'AD05 email too long');
SELECT throws_ok($$INSERT INTO public.admin_user (id_auth_user, email) VALUES (gen_random_uuid(), 'admin@fasolya.test')$$, '23505', NULL, 'AD05 the same email twice');
SELECT throws_ok($$INSERT INTO public.admin_user (id_auth_user, email) VALUES ('aaaaaaaa-0000-4000-8000-000000000001', 'two@fasolya.test')$$, '23505', NULL, 'AD05 the same login twice');
SELECT lives_ok($$INSERT INTO public.admin_user (email) VALUES ('new@fasolya.test'), ('new2@fasolya.test')$$, 'AD05 admins not signed in yet have no login (0379), and do not clash');
SELECT throws_ok($$UPDATE public.admin_user SET disabled_at = created_at - interval '1 day' WHERE id = 1000$$, '23514', NULL, 'AD05 switched off before it was added');

-- AD06 admin_action: a month needs its business, other actions none; a reason; only added, never changed or deleted
SELECT lives_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason, details)
                  VALUES (1000, 901, 'add_month', 'paid 15 USD cash, receipt 41', '{"id_business_subscription": 1}')$$, 'AD06 a month added by hand, with its reason');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, action, reason) VALUES (1000, 'add_month', 'paid in cash')$$, '23514', NULL, 'AD06 a month for no business');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason) VALUES (1000, 901, 'add_alert_email', 'dev email')$$, '23514', NULL, 'AD06 an alert email "for a business"');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason) VALUES (1000, 901, 'delete_business', 'why not')$$, '23514', NULL, 'AD06 an action that does not exist');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason) VALUES (1000, 901, 'add_month', '  ')$$, '23514', NULL, 'AD06 no reason');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason) VALUES (1000, 901, 'add_month', repeat('x', 501))$$, '23514', NULL, 'AD06 a reason too long');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason, details) VALUES (1000, 901, 'add_month', 'cash', '[1]')$$, '23514', NULL, 'AD06 details not an object');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason) VALUES (99, 901, 'add_month', 'cash')$$, '23503', NULL, 'AD06 an admin who does not exist');
SELECT throws_ok($$INSERT INTO public.admin_action (id_admin_user, id_business, action, reason) VALUES (1000, 999999, 'add_month', 'cash')$$, '23503', NULL, 'AD06 a business that does not exist');
SELECT throws_ok($$UPDATE public.admin_action SET reason = 'it was a gift' WHERE id_admin_user = 1000$$, '23514', NULL, 'AD06 the record cannot be changed (APPEND_ONLY)');
SELECT throws_ok($$DELETE FROM public.admin_action WHERE id_admin_user = 1000$$, '23514', NULL, 'AD06 the record cannot be deleted (APPEND_ONLY)');
SELECT throws_ok($$DELETE FROM public.admin_user WHERE id = 1000$$, '23503', NULL, 'AD06 an admin with a record cannot be deleted, only switched off');

-- AD07 admin_backup_run
SELECT lives_ok($$INSERT INTO public.admin_backup_run (name, file_name, size_bytes) VALUES ('dev', 'fasolya-dev-2026-12-20T0459Z.dump.gpg', 5371103)$$, 'AD07 a night''s copy');
SELECT throws_ok($$INSERT INTO public.admin_backup_run (name, file_name, size_bytes) VALUES ('dev', 'fasolya-dev-2026-12-20T0459Z.dump.gpg', 5371103)$$, '23505', NULL, 'AD07 the same copy twice');
SELECT throws_ok($$INSERT INTO public.admin_backup_run (name, file_name, size_bytes) VALUES ('dev', 'tiny.gpg', 1000)$$, '23514', NULL, 'AD07 a copy too small to be real');
SELECT throws_ok($$INSERT INTO public.admin_backup_run (name, file_name, size_bytes) VALUES ('Prod Copy', 'a.gpg', 5000)$$, '23514', NULL, 'AD07 a folder name with spaces and capitals');
SELECT throws_ok($$INSERT INTO public.admin_backup_run (name, file_name, size_bytes) VALUES ('dev', E'a\nb.gpg', 5000)$$, '23514', NULL, 'AD07 a control character in the file name');
SELECT throws_ok($$INSERT INTO public.admin_backup_run (name, file_name, size_bytes) VALUES ('dev', '', 5000)$$, '23514', NULL, 'AD07 an empty file name');

-- AD08 admin_alert: a business for every kind but the backup, a code for a critical error, times that make sense
SELECT lives_ok($$INSERT INTO public.admin_alert (kind, id_business, ref, times) VALUES ('critical_error', 901, 'INVALID_VALUE', 500)$$, 'AD08 INVALID_VALUE at 901, 500 times');
SELECT lives_ok($$INSERT INTO public.admin_alert (kind) VALUES ('backup_missing')$$, 'AD08 a missing backup, of no business');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business) VALUES ('backup_missing', 901)$$, '23514', NULL, 'AD08 a missing backup "of a business"');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind) VALUES ('shop_pc_silent')$$, '23514', NULL, 'AD08 a silent shop PC of no business');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business) VALUES ('critical_error', 901)$$, '23514', NULL, 'AD08 a critical error without its code');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business, ref) VALUES ('sync_stuck', 901, 'X')$$, '23514', NULL, 'AD08 a code on a kind that has none');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business, ref) VALUES ('critical_error', 901, 'bad code; drop')$$, '23514', NULL, 'AD08 a code with spaces and signs');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business) VALUES ('coffee_low', 901)$$, '23514', NULL, 'AD08 a kind that does not exist');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business, times) VALUES ('sync_stuck', 901, 0)$$, '23514', NULL, 'AD08 zero times');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business, first_at, last_at) VALUES ('sync_stuck', 901, now(), now() - interval '1 hour')$$, '23514', NULL, 'AD08 last seen before first seen');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business, first_at, email_sent_at) VALUES ('sync_stuck', 901, now(), now() - interval '1 hour')$$, '23514', NULL, 'AD08 emailed before it was found');
SELECT throws_ok($$INSERT INTO public.admin_alert (kind, id_business) VALUES ('sync_stuck', 999999)$$, '23503', NULL, 'AD08 a business that does not exist');

-- AD09 admin_alert_email: as many addresses as wanted, each once while it gets the emails, removed with who removed it
SELECT lives_ok($$INSERT INTO public.admin_alert_email (email, id_admin_user_added) VALUES ('dev1@fasolya.test', 1000), ('dev2@fasolya.test', 1000), ('ops@example.test', 1000)$$,
  'AD09 three addresses, one of them not an admin');
SELECT throws_ok($$INSERT INTO public.admin_alert_email (email, id_admin_user_added) VALUES ('dev1@fasolya.test', 1000)$$, '23505', NULL, 'AD09 the same address twice');
SELECT throws_ok($$INSERT INTO public.admin_alert_email (email, id_admin_user_added) VALUES ('Dev3@fasolya.test', 1000)$$, '23514', NULL, 'AD09 upper case');
SELECT throws_ok($$INSERT INTO public.admin_alert_email (email, id_admin_user_added) VALUES ('dev3 @fasolya', 1000)$$, '23514', NULL, 'AD09 not an address');
SELECT throws_ok($$UPDATE public.admin_alert_email SET removed_at = now() WHERE email = 'dev1@fasolya.test'$$, '23514', NULL, 'AD09 removed by nobody');
SELECT throws_ok($$UPDATE public.admin_alert_email SET removed_at = added_at - interval '1 day', id_admin_user_removed = 1000 WHERE email = 'dev1@fasolya.test'$$, '23514', NULL, 'AD09 removed before it was added');
SELECT lives_ok($$UPDATE public.admin_alert_email SET removed_at = now(), id_admin_user_removed = 1000 WHERE email = 'dev1@fasolya.test'$$, 'AD09 removed');
SELECT lives_ok($$INSERT INTO public.admin_alert_email (email, id_admin_user_added) VALUES ('dev1@fasolya.test', 1000)$$, 'AD09 a removed address may be added again');
SELECT throws_ok($$INSERT INTO public.admin_alert_email (email, id_admin_user_added) VALUES ('x@fasolya.test', 99)$$, '23503', NULL, 'AD09 added by an admin who does not exist');

-- AD10 admin_push_subscription
SELECT lives_ok($$INSERT INTO public.admin_push_subscription (id_admin_user, endpoint, p256dh, auth_secret, language) VALUES (1000, 'https://fcm.googleapis.com/fcm/send/a', 'k', 's', 'en')$$, 'AD10 a device');
SELECT throws_ok($$INSERT INTO public.admin_push_subscription (id_admin_user, endpoint, p256dh, auth_secret, language) VALUES (1000, 'https://fcm.googleapis.com/fcm/send/a', 'k', 's', 'ar')$$, '23505', NULL, 'AD10 the same device twice');
SELECT throws_ok($$INSERT INTO public.admin_push_subscription (id_admin_user, endpoint, p256dh, auth_secret, language) VALUES (1000, 'https://fcm.googleapis.com/fcm/send/b', 'k', 's', 'fr')$$, '23514', NULL, 'AD10 a language the app does not have');
SELECT throws_ok($$INSERT INTO public.admin_push_subscription (id_admin_user, endpoint, p256dh, auth_secret, language) VALUES (1000, repeat('x', 2001), 'k', 's', 'en')$$, '23514', NULL, 'AD10 an address too long');
SELECT throws_ok($$INSERT INTO public.admin_push_subscription (id_admin_user, endpoint, p256dh, auth_secret, language) VALUES (99, 'https://fcm.googleapis.com/fcm/send/c', 'k', 's', 'en')$$, '23503', NULL, 'AD10 an admin who does not exist');

-- SV01 the active shop PC reports its version in cloud mode (a printer PC), and the cloud keeps it with the time
SELECT atk.allowed(:'pc', $$SELECT public.report_server_version('1.9.0')$$, 'SV01 a cloud business''s printer PC reports 1.9.0');
SELECT is((SELECT server_version FROM public.business_sync WHERE id_business = 901), '1.9.0', 'SV01 saved');
SELECT ok((SELECT server_version_at > now() - interval '1 minute' FROM public.business_sync WHERE id_business = 901), 'SV01 with its time');

-- SV02 and in hybrid, through either of its logins; a new version replaces the old
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT atk.allowed(:'sync', $$SELECT public.report_server_version('1.10.2')$$, 'SV02 a hybrid shop PC reports 1.10.2');
SELECT is((SELECT server_version FROM public.business_sync WHERE id_business = 901), '1.10.2', 'SV02 the new version replaces the old');

-- SV03 a version that is not x.y.z is refused, and nothing is saved
SELECT atk.refused(:'pc', format('SELECT public.report_server_version(%s)', v), 'INVALID_VALUE', 'SV03 refused: ' || v)
  FROM (VALUES ('NULL'), (quote_literal('')), (quote_literal('1.9')), (quote_literal('1.9.0.1')), (quote_literal('v1.9.0')),
               (quote_literal('1.9.0-beta')), (quote_literal('123456.1.1')), (quote_literal('1.9.0; DROP TABLE x')),
               (quote_literal(repeat('9', 5000))), (quote_literal(' 1.9.0'))) x(v);

-- SV04 nobody else reports: a replaced PC, the owner, staff, a customer, anon, another business's PC
SELECT is(atk.run(:'old_pc', $$SELECT public.report_server_version('2.0.0')$$), 'SERVER_REPLACED', 'SV04 a replaced PC');
SELECT atk.refused(r, $$SELECT public.report_server_version('2.0.0')$$, c, 'SV04 refused: ' || coalesce(r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION'), (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.cust(atk.c(1)), 'NO_PERMISSION'),
               (atk.anon(), '42501')) v(r, c);
SELECT atk.refused(atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.report_server_version('2.0.0')$$,
  'SERVER_REPLACED', 'SV04 901''s PC id on 902 is not 902''s PC');
SELECT is((SELECT server_version FROM public.business_sync WHERE id_business = 902), NULL, 'SV04 902 untouched');
SELECT is((SELECT server_version FROM public.business_sync WHERE id_business = 901), '1.10.2', 'SV04 901 still 1.10.2');

-- SV05 a closed business's PC is refused (CLOSED BUSINESS RULE)
UPDATE public.business SET closed_at = now() WHERE id = 901;
SELECT atk.refused(:'pc', $$SELECT public.report_server_version('2.0.0')$$, 'BUSINESS_CLOSED', 'SV05 the business is closed');
UPDATE public.business SET closed_at = NULL WHERE id = 901;

-- SV06 the table itself refuses a bad version written straight into it, past the function
SELECT throws_ok($$UPDATE public.business_sync SET server_version = 'banana', server_version_at = now() WHERE id_business = 901$$, '23514', NULL, 'SV06 not x.y.z');
SELECT throws_ok($$UPDATE public.business_sync SET server_version = '2.0.0', server_version_at = NULL WHERE id_business = 901$$, '23514', NULL, 'SV06 a version without its time');
SELECT throws_ok($$UPDATE public.business_sync SET server_version = NULL, server_version_at = now() WHERE id_business = 901$$, '23514', NULL, 'SV06 a time without its version');

SELECT * FROM finish();
ROLLBACK;
