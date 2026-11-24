-- sql_test/attack/19_staff_login.sql — the staff and owner POS login and the owner's dangerous actions (category C, G, P):
-- LOGIN TRY LIMIT RULE, STAFF PASSWORD RULE (0061) and OWNER REAUTH RULE (0062). Who may call the login check, guessing
-- from one address, the real person on another address, bad inputs, weak passwords, and the owner's POS login trying
-- the actions only the owner's email login may do. Ends with two catalog guards so a future function cannot skip them.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.login(p_slug text, p_user text, p_pass text, p_ip text) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val('{"role":"fasolya_login"}', format('SELECT public.check_staff_password(%L, %L, %L, %L::inet)', p_slug, p_user, p_pass, p_ip)) $f$;
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff(5001, 'waiter', 'Waiter#2026', NULL, NULL)$$, 'S00 setup: the waiter''s password');
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff(5004, 'suspended', 'Susp#2026', NULL, NULL)$$, 'S00 setup: the suspended member''s password');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_owner_pos_login('boss', 'Boss#2026')$$, 'S00 setup: the owner''s POS login');

-- S01: only the login servers' role may call the check, and nobody reads or writes the wrong tries
SELECT ok(has_function_privilege('fasolya_login', 'public.check_staff_password(text, text, text, inet)', 'EXECUTE'), 'S01 fasolya_login may check a login');
SELECT ok(NOT has_function_privilege(r, 'public.check_staff_password(text, text, text, inet)', 'EXECUTE'), 'S01 ' || r || ' may not check a login (it could send any address)')
  FROM unnest(ARRAY['authenticated', 'anon', 'fasolya_local_server']) r WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r);
SELECT is(atk.run(atk.staff(901, 5003), $$SELECT public.check_staff_password('atk-rest', 'waiter', 'x', '1.2.3.4')$$), '42501', 'S01 a staff login calls the check');
SELECT is(atk.run(atk.anon(), $$SELECT public.check_staff_password('atk-rest', 'waiter', 'x', '1.2.3.4')$$), '42501', 'S01 anon calls the check');
SELECT is(atk.run(r, s), '42501', 'S01 ' || (r ->> 'role') || ': ' || s)
  FROM unnest(ARRAY[atk.owner(901), '{"role":"fasolya_login"}'::jsonb]) r,
       unnest(ARRAY['SELECT * FROM public.login_attempt', $$INSERT INTO public.login_attempt (ip, organization_slug, username) VALUES ('1.1.1.1', 'a', 'b')$$,
                    'DELETE FROM public.login_attempt']) s;
SELECT is((SELECT string_agg(p.proname, ', ') FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND has_function_privilege('fasolya_login', p.oid, 'EXECUTE') AND p.proname <> 'check_staff_password'), NULL,
  'S01 GUARD fasolya_login may call no other function');
SELECT ok(NOT has_table_privilege('fasolya_login', c.oid, 'SELECT') AND NOT has_table_privilege('fasolya_login', c.oid, 'INSERT'),
          'S01 GUARD fasolya_login has no right on table ' || c.relname)
  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relname IN ('staff', 'login_attempt', 'business');
SELECT ok((SELECT NOT rolsuper AND NOT rolcanlogin AND NOT rolbypassrls AND NOT rolcreaterole FROM pg_roles WHERE rolname = 'fasolya_login'),
  'S01 fasolya_login is not a superuser, cannot log in itself, does not skip RLS');

-- S02: the right login, and wrong ones that all answer the same
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.1.0.1') - 'is_admin', '{"ok": true, "id_staff": 5001, "id_business": 901}', 'S02 allowed: the waiter logs in');
SELECT is(pg_temp.login(' ATK-Rest ', ' Boss ', 'Boss#2026', '10.1.0.1') ->> 'is_admin', 'true', 'S02 allowed: the owner''s POS login (names ignore capitals and spaces)');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'waiter#2026', '10.1.0.2'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S02 the password ignores no capitals');
SELECT is(pg_temp.login('atk-rest', 'ghost', 'Waiter#2026', '10.1.0.2'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S02 a username that does not exist: the same answer');
SELECT is(pg_temp.login('nowhere', 'waiter', 'Waiter#2026', '10.1.0.2'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S02 a business that does not exist: the same answer');
SELECT is(pg_temp.login('atk-clinic', 'waiter', 'Waiter#2026', '10.1.0.2'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S02 the same username at another business (A: isolation)');
SELECT is(pg_temp.login('atk-rest', 'removed', 'x', '10.1.0.2'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S02 a removed member');
SELECT is(pg_temp.login('atk-rest', 'suspended', 'Susp#2026', '10.1.0.3'), '{"ok": false, "code": "STAFF_INACTIVE"}', 'S02 a suspended member with the right password');
SELECT is(pg_temp.login('atk-rest', 'waiter', NULL, '10.1.0.2'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S02 no password');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE ip = '10.1.0.2')::int, 6, 'S02 every wrong try is counted, never the password itself');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.login_attempt WHERE to_jsonb(login_attempt)::text ~ 'Waiter#2026'), 'S02 no typed password is stored');

-- S03: guessing from one address blocks that address only
SELECT pg_temp.login('atk-rest', 'boss', 'Guess#' || n, '203.0.113.9') FROM generate_series(1, 5) n;
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '203.0.113.9') ->> 'code', 'LOGIN_BLOCKED', 'S03 5 wrong tries: the address is blocked, even with the right password');
SELECT ok((pg_temp.login('atk-rest', 'boss', 'x', '203.0.113.9') ->> 'retry_after')::timestamptz BETWEEN now() + interval '14 minutes' AND now() + interval '15 minutes',
  'S03 the answer says when to try again');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE ip = '203.0.113.9')::int, 5, 'S03 tries while blocked are not saved (nothing to fill the table with)');
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '198.51.100.4') ->> 'ok', 'true', 'S03 the real owner on another address is not blocked');
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '2001:db8::1') ->> 'ok', 'true', 'S03 an IPv6 address works too');
-- a different username from the guessing address: allowed until the address limit
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '203.0.113.9') ->> 'ok', 'true', 'S03 another username from that address still works');
SELECT pg_temp.login('atk-rest', 'user' || n, 'x', '203.0.113.9') FROM generate_series(1, 15) n;
SELECT is(pg_temp.login('atk-shop', 'anyone', 'x', '203.0.113.9') ->> 'code', 'LOGIN_BLOCKED', 'S03 20 wrong tries from one address: blocked for every username and business');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '203.0.113.10') ->> 'ok', 'true', 'S03 the next address is not affected');
UPDATE public.login_attempt SET failed_at = failed_at - interval '16 minutes' WHERE ip = '203.0.113.9';
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '203.0.113.9') ->> 'ok', 'true', 'S03 after 15 minutes the address may try again');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE ip = '203.0.113.9' AND username = 'boss')::int, 0, 'S03 a right login clears that address''s tries for it');

-- S04: bad inputs never break it and never get in
SELECT is(atk.run('{"role":"fasolya_login"}', $$SELECT public.check_staff_password('atk-rest', 'waiter', 'Waiter#2026', NULL)$$), 'INVALID_VALUE', 'S04 no address');
SELECT is(pg_temp.login(NULL, NULL, NULL, '10.9.9.9'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S04 everything empty');
SELECT is(pg_temp.login(repeat('a', 5000), repeat('b', 5000), repeat('c', 100000), '10.9.9.9'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S04 huge inputs');
SELECT is(pg_temp.login('atk-rest', $$waiter' OR '1'='1$$, $$' OR '1'='1$$, '10.9.9.9'), '{"ok": false, "code": "WRONG_LOGIN"}', 'S04 SQL text');
SELECT is(pg_temp.login('atk-rest', 'waiter', (SELECT password_hash FROM public.staff WHERE id_business = 901 AND id = 5001), '10.9.9.9') ->> 'ok', 'false',
  'S04 the stolen hash itself is not a password');
SELECT is((SELECT max(char_length(organization_slug)) || '/' || max(char_length(username)) FROM public.login_attempt WHERE ip = '10.9.9.9'), '40/50',
  'S04 a long name is cut, not stored whole');

-- S05: a closed business: nobody logs in
SELECT atk.allowed(atk.owner(904), $$SELECT public.update_staff(5001, 'waiter', 'Waiter#2026', NULL, NULL)$$, 'S05 setup: the hotel waiter''s password');
SELECT atk.allowed(atk.owner_email(904), 'SELECT public.close_business()', 'S05 setup: the hotel closes');
SELECT is(pg_temp.login('atk-hotel', 'waiter', 'Waiter#2026', '10.5.5.5'), '{"ok": false, "code": "BUSINESS_CLOSED"}', 'S05 the right password at a closed business');

-- S06: STAFF PASSWORD RULE: weak passwords are refused everywhere a password is set, and nothing is saved
SELECT atk.refused(atk.owner(901), format('SELECT public.add_staff(%L, %L)', 'newcook', p), 'WEAK_PASSWORD', 'S06 add_staff with ' || quote_literal(p))
  FROM unnest(ARRAY['1234', 'Ab#12', 'abcdefgh', '12345678', 'abcd1234', 'abcd!@#$', '1234!@#$', '١٢٣٤٥٦٧!', '        ',
                    repeat('ر', 40) || '1!', 'abc 1234']) p;
SELECT atk.refused(atk.owner(901), $$SELECT public.update_staff(5001, 'waiter', 'pass1234', NULL, NULL)$$, 'WEAK_PASSWORD', 'S06 update_staff with a weak password');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_owner_pos_login('boss', 'boss1234')$$, 'WEAK_PASSWORD', 'S06 the owner''s POS password, weak');
SELECT atk.allowed(atk.owner(901), format('SELECT public.add_staff(%L, %L)', 'cook' || n, p), 'S06 allowed: ' || p)
  FROM unnest(ARRAY['Riva#2026', 'ريڤا#2026', 'ܪܝܒܐ!123', 'رێڤا؟١٢٣٤', 'chef.2026 x']) WITH ORDINALITY x(p, n);
SELECT ok(atk.run(atk.owner(901), $$SELECT public.update_staff(5001, 'waiter', NULL, NULL, NULL)$$) = 'ok', 'S06 allowed: no new password keeps the old one');
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~ 'password_hash' AND p.prosrc ~ 'crypt\(' AND p.prosrc ~* '(insert into|update) public\.staff'
            AND p.prosrc !~ 'fn_check_password\('), NULL,
  'S06 GUARD every function that saves a password hash checks the password first');

-- S07: OWNER REAUTH RULE: the four dangerous owner actions refuse the owner's POS login and an old email login
SELECT atk.refused(c, f, 'REAUTH_NEEDED', 'S07 ' || l || ': ' || f)
  FROM unnest(ARRAY[atk.owner(902), atk.owner_email(902, '11 minutes'), atk.owner(902) || '{"amr":[{"method":"otp","timestamp":9999999999}]}'::jsonb])
         WITH ORDINALITY x(c, i)
       CROSS JOIN LATERAL (SELECT (ARRAY['the POS login', 'an email login 11 minutes old', 'a code login, not the password'])[x.i] AS l) y,
       unnest(ARRAY['SELECT public.close_business()', 'SELECT public.approve_local_server(gen_random_uuid())',
                    $$SELECT public.request_mode_switch('hybrid')$$, 'SELECT public.go_back_to_cloud()']) f;
SELECT atk.refused(atk.staff(902, 5003) || '{"email":"owner902@atk.test","amr":[{"method":"password","timestamp":9999999999}]}',
  'SELECT public.close_business()', 'NO_PERMISSION', 'S07 staff with every permission and a fresh password time are still not the owner');
SELECT atk.refused(atk.owner_email(902) || '{"email":"old@atk.test"}', 'SELECT public.close_business()', 'LOGIN_AGAIN', 'S07 an email login with the old email');
SELECT atk.allowed(atk.owner_email(902, '9 minutes'), 'SELECT public.approve_local_server(gen_random_uuid())', 'S07 allowed: the owner typed the password 9 minutes ago');

-- S08 GUARD: every owner-only function calls fn_owner_reauth, or is listed here with its reason, so a new dangerous
-- owner action cannot skip it.
--   runs on both servers, where the local server has only the POS login (owner's decision 2026-11-23: only closing,
--   pairing and switching modes need the email login): add_currency, update_currency, delete_currency, set_exchange_rate,
--   add_staff, update_staff, set_owner_pos_login
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~ 'fn_staff_login\(NULL, true\)' AND p.prosrc !~ 'fn_owner_reauth\('
            AND p.proname <> ALL (ARRAY['add_currency', 'update_currency', 'delete_currency', 'set_exchange_rate', 'add_staff',
                                        'update_staff', 'set_owner_pos_login'])), NULL,
  'S08 GUARD every owner-only function asks for the email login or is listed with its reason');
SELECT is((SELECT string_agg(f, ', ') FROM unnest(ARRAY['approve_local_server', 'close_business', 'request_mode_switch', 'go_back_to_cloud',
            'request_email_change']) f WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = f AND prosrc ~ 'fn_owner_reauth\(')), NULL,
  'S08 GUARD the five still ask for it');

SELECT * FROM finish();
ROLLBACK;
