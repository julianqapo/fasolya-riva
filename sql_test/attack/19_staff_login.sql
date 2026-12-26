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
SELECT ok(has_function_privilege('fasolya_login', 'public.check_staff_password(text, text, text, inet, text)', 'EXECUTE'), 'S01 fasolya_login may check a login');
SELECT ok(NOT has_function_privilege(r, 'public.check_staff_password(text, text, text, inet, text)', 'EXECUTE'), 'S01 ' || r || ' may not check a login (it could send any address)')
  FROM unnest(ARRAY['authenticated', 'anon', 'fasolya_local_server']) r WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r);
SELECT is(atk.run(atk.staff(901, 5003), $$SELECT public.check_staff_password('atk-rest', 'waiter', 'x', '1.2.3.4')$$), '42501', 'S01 a staff login calls the check');
SELECT is(atk.run(atk.anon(), $$SELECT public.check_staff_password('atk-rest', 'waiter', 'x', '1.2.3.4')$$), '42501', 'S01 anon calls the check');
SELECT is(atk.run(r, s), '42501', 'S01 ' || (r ->> 'role') || ': ' || s)
  FROM unnest(ARRAY[atk.owner(901), '{"role":"fasolya_login"}'::jsonb]) r,
       unnest(ARRAY['SELECT * FROM public.login_attempt', $$INSERT INTO public.login_attempt (ip, organization_slug, username) VALUES ('1.1.1.1', 'a', 'b')$$,
                    'DELETE FROM public.login_attempt']) s;
SELECT is((SELECT string_agg(p.proname, ', ') FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND has_function_privilege('fasolya_login', p.oid, 'EXECUTE')
            -- the signing function's two checks: a staff login, and a shop PC asking for its cloud logins (0159)
            AND p.proname NOT IN ('check_staff_password', 'check_local_server')), NULL,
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
SELECT is((SELECT count(*) FROM public.login_attempt WHERE ip = '203.0.113.9' AND username = 'boss' AND NOT succeeded)::int, 0, 'S03 a right login clears that address''s tries for it');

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

-- S07: OWNER REAUTH RULE: the seven dangerous owner actions refuse every login without an email code: the owner's POS login,
-- a password login (0186) and a token whose only entry is a refresh (EMAIL_LOGIN_NEEDED, 0313)
SELECT atk.refused(c, f, 'EMAIL_LOGIN_NEEDED', 'S07 ' || l || ': ' || f)
  FROM unnest(ARRAY[atk.owner(902), atk.owner_email(902, '0', 'password'), atk.owner_email(902, '0', 'token_refresh')])
         WITH ORDINALITY x(c, i)
       CROSS JOIN LATERAL (SELECT (ARRAY['the POS login', 'a password just typed', 'only a token refresh'])[x.i] AS l) y,
       unnest(ARRAY['SELECT public.close_business()', 'SELECT public.approve_local_server(gen_random_uuid())',
                    'SELECT public.disconnect_local_server()',
                    $$SELECT public.request_mode_switch('hybrid')$$, 'SELECT public.go_back_to_cloud()',
                    $$SELECT public.request_email_change(gen_random_uuid(), 'new@atk.test')$$,
                    $$SELECT public.request_owner_pos_password('New#Pass2026')$$]) f;
SELECT atk.refused(atk.staff(902, 5003) || '{"email":"owner902@atk.test","amr":[{"method":"password","timestamp":9999999999}]}',
  'SELECT public.close_business()', 'NO_PERMISSION', 'S07 staff with every permission and a fresh password time are still not the owner');
SELECT atk.refused(atk.owner_email(902) || '{"email":"old@atk.test"}', 'SELECT public.close_business()', 'LOGIN_AGAIN', 'S07 an email login with the old email');
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.request_local_server(%L)', atk.secret('pc 1')), 'S07 setup: a PC waits');
SELECT atk.allowed(atk.owner_email(902, '9 hours'), format('SELECT public.approve_local_server(%L)', atk.pc('pc 1')),
  'S07 allowed: the owner signed in with an email code 9 hours ago (0313; refused before)');
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.request_local_server(%L)', atk.secret('pc 2')), 'S07 setup: another PC waits');
SELECT atk.allowed(atk.owner_email(902, '9 minutes', 'otp'), format('SELECT public.approve_local_server(%L)', atk.pc('pc 2')),
  'S07 allowed: the owner logged in with an email code 9 minutes ago (0093)');

-- S08 GUARD: every owner-only function calls fn_owner_reauth, or is listed here with its reason, so a new dangerous
-- owner action cannot skip it.
--   runs on both servers, where the local server has only the POS login (owner's decision 2026-11-23: only closing,
--   pairing and switching modes need the email login): add_currency, update_currency, delete_currency, set_exchange_rate,
--   add_staff, update_staff, set_owner_pos_login
--   switches nothing off, so any owner login may do it (SERVER APPROVAL RULE): reject_local_server; and taking back the owner's
--   own move back to the cloud (SYNC BARRIER, 0285), after which the business simply stays on its shop PC: cancel_move_to_cloud
--   a public address that switches nothing off (BUSINESS DIRECTORY RULE): set_business_location; letting search engines show the
--   page anyone with the link already sees (SEARCH LISTING RULE): set_search_listing
--   reads only, the Shop PC card (0159): get_local_server_status; the Online payments card (0295): get_payment_gateways
--   switching online payment on or off with logins the provider already accepted, which changes where no money goes (ONLINE
--   PAYMENT GATEWAY RULE; saving the logins asks for the email login, payment_gateway_owner): set_payment_gateway_enabled
--   the owner's email login at any time, never the POS login (owner, 2026-12-13, 0310: saving a payment account must not
--   need a sign-in from the last 10 minutes): payment_gateway_owner (its own check, tested in 91_payment_gateway and below)
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~ 'fn_staff_login\(NULL, true\)' AND p.prosrc !~ 'fn_owner_reauth\('
            AND p.proname <> ALL (ARRAY['add_currency', 'update_currency', 'delete_currency', 'set_exchange_rate', 'add_staff',
                                        'update_staff', 'set_owner_pos_login', 'reject_local_server', 'cancel_move_to_cloud', 'set_business_location', 'set_search_listing',
                                        'get_local_server_status', 'get_payment_gateways', 'set_payment_gateway_enabled', 'payment_gateway_owner'])), NULL,
  'S08 GUARD every owner-only function asks for the email login or is listed with its reason');
SELECT is((SELECT string_agg(f, ', ') FROM unnest(ARRAY['approve_local_server', 'disconnect_local_server', 'close_business', 'request_mode_switch', 'go_back_to_cloud',
            'request_email_change', 'request_owner_pos_password']) f WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = f AND prosrc ~ 'fn_owner_reauth\(')), NULL,
  'S08 GUARD the seven still ask for it');
SELECT ok((SELECT prosrc ~ 'EMAIL_LOGIN_NEEDED' AND prosrc ~ '''otp''' FROM pg_proc WHERE proname = 'payment_gateway_owner'),
  'S08 GUARD payment_gateway_owner still refuses a login without an email code (the POS login)');

-- S09: STAFF TOKEN RULE (0063). A POS token as signed by a login server, issued p_ago before now, lasting p_life.
CREATE FUNCTION pg_temp.pos(p_b bigint, p_s bigint, p_ago interval, p_life interval DEFAULT '8 hours') RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT (atk.staff(p_b, p_s) - 'iat' - 'exp') || jsonb_build_object('iat', floor(extract(epoch FROM now() - p_ago)),
               'exp', floor(extract(epoch FROM now() - p_ago + p_life))) $f$;
SELECT atk.allowed(pg_temp.pos(902, 5001, '1 hour'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'S09 allowed: a token from an hour ago, nothing changed since');
SELECT is((SELECT login_valid_from FROM public.staff WHERE id_business = 903 AND id = 5002), NULL, 'S09 a member whose login never changed has no login_valid_from');
SELECT atk.allowed(atk.owner(902), $$SELECT public.update_staff(5001, 'waiter', 'Waiter#2027', NULL, NULL)$$, 'S09 setup: the owner changes the waiter''s password');
SELECT atk.refused(pg_temp.pos(902, 5001, '1 hour'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN', 'S09 the token from before the password change');
SELECT is(atk.q(pg_temp.pos(902, 5001, '1 hour'), 'SELECT count(*) FROM public.reservation')::int, 0, 'S09 ...reads no bills');
SELECT is(atk.q(pg_temp.pos(902, 5001, '1 hour'), 'SELECT count(*) FROM public.staff')::int, 0, 'S09 ...reads no staff');
SELECT atk.allowed(pg_temp.pos(902, 5001, '0'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'S09 allowed: logged in again after the change');
-- 0227: a password change dated in the future, as a shop PC whose clock was fast with no internet dates it, and that row synced;
-- once the right time is known, a new login is not "made before the change". Before 0227 it was refused for the 3 hours.
UPDATE public.staff SET login_valid_from = now() + interval '3 hours' WHERE id_business = 902 AND id = 5001;
SELECT atk.allowed(pg_temp.pos(902, 5001, '0'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'S09 allowed: a new login after a change dated in the future (the cloud: now)');
SELECT atk.refused(pg_temp.pos(902, 5001, '1 hour'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN', 'S09 ...a token from before it stays refused');
-- the shop PC: its program gives the right time (app.login_now, fn_login_time); read only, so nothing here is queued for sync
CREATE TEMP TABLE s09_origin AS SELECT current_setting('app.origin', true) AS o;
SELECT set_config('app.origin', 'local', false), set_config('app.login_now', now()::text, false);
SELECT ok(atk.q(pg_temp.pos(902, 5001, '0'), 'SELECT count(*) FROM public.staff')::int > 0, 'S09 the shop PC with its clock set right: the new login reads');
SELECT is(atk.q(pg_temp.pos(902, 5001, '1 hour'), 'SELECT count(*) FROM public.staff')::int, 0, 'S09 ...a token from before the change reads nothing');
SELECT set_config('app.login_now', (now() + interval '4 hours')::text, false);
SELECT is(atk.q(pg_temp.pos(902, 5001, '0'), 'SELECT count(*) FROM public.staff')::int, 0, 'S09 the shop PC while its clock is still fast: the change stands as dated');
SELECT set_config('app.origin', COALESCE((SELECT o FROM s09_origin), ''), false), set_config('app.login_now', '', false);
-- 0228: a login signed while the clock was fast (its time ahead of now) and a change made after the clock was set right. Before
-- 0228 the old login carried a later time than the change and worked until the right time reached it (up to an hour)
UPDATE public.staff SET login_valid_from = now() - interval '15 minutes' WHERE id_business = 902 AND id = 5001;
SELECT atk.refused(pg_temp.pos(902, 5001, '-40 minutes'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN',
  'S09 a login from a fast clock, the password changed 15 minutes ago: it may be older than the change, refused');
SELECT is(atk.q(pg_temp.pos(902, 5001, '-40 minutes'), 'SELECT count(*) FROM public.staff')::int, 0, 'S09 ...reads nothing');
UPDATE public.staff SET login_valid_from = now() - interval '2 hours' WHERE id_business = 902 AND id = 5001;
SELECT atk.allowed(pg_temp.pos(902, 5001, '-40 minutes'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$,
  'S09 allowed: a login from a fast clock, the change 2 hours ago (before any time it could have been made)');
UPDATE public.staff SET login_valid_from = now() - interval '1 minute' WHERE id_business = 902 AND id = 5001;
SELECT atk.allowed(pg_temp.pos(902, 5001, '-30 seconds'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$,
  'S09 allowed: a new login just after a change, its time a few seconds ahead (the signing function''s clock)');
-- a new username, a suspension, a removal log out too; a reactivation does not bring an old token back
SELECT atk.allowed(atk.owner(903), $$SELECT public.update_staff(5001, 'waiter2', NULL, NULL, NULL)$$, 'S09 setup: a new username');
SELECT atk.refused(pg_temp.pos(903, 5001, '1 hour'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN', 'S09 the token from before the new username');
SELECT atk.allowed(atk.owner(902), $$SELECT public.update_staff(5003, 'all', NULL, false, NULL)$$, 'S09 setup: suspended');
SELECT atk.allowed(atk.owner(902), $$SELECT public.update_staff(5003, 'all', NULL, true, NULL)$$, 'S09 setup: active again');
SELECT atk.refused(pg_temp.pos(902, 5003, '1 hour'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN', 'S09 a token from before a suspension stays dead after reactivation');
SELECT atk.allowed(atk.owner(903), $$SELECT public.update_staff(5002, 'nobody', NULL, true, false)$$, 'S09 setup: saving without any change');
SELECT is((SELECT login_valid_from FROM public.staff WHERE id_business = 903 AND id = 5002), NULL, 'S09 saving without a change logs nobody out');
-- tokens without a short lifetime
SELECT atk.refused(atk.staff(901, 5003) - 'iat', $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN', 'S09 a POS token without iat');
SELECT atk.refused(atk.staff(901, 5003) - 'exp', $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN', 'S09 a POS token without exp');
SELECT atk.refused(pg_temp.pos(901, 5003, '0', '12 hours 1 second'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'LOGIN_AGAIN', 'S09 a POS token longer than 12 hours');
SELECT is(atk.q(pg_temp.pos(901, 5003, '0', '30 days'), 'SELECT count(*) FROM public.place')::int, 0, 'S09 ...reads nothing');
SELECT atk.allowed(pg_temp.pos(901, 5003, '0', '12 hours'), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'S09 allowed: exactly 12 hours');
-- the owner: a new POS password logs out the POS devices, never the owner's email login
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.set_owner_pos_login('boss', 'Boss#2027')$$, 'S09 setup: the owner changes the POS password');
SELECT atk.refused(pg_temp.pos(901, (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), '1 hour'), 'SELECT public.add_currency(''EUR'', ''E'')',
  'LOGIN_AGAIN', 'S09 the owner''s old POS token (seen by someone else) stops at once');
SELECT atk.allowed(atk.owner_email(901) || jsonb_build_object('iat', floor(extract(epoch FROM now() - interval '1 hour'))),
  'SELECT public.add_currency(''EUR'', ''E'')', 'S09 allowed: the owner''s email login from an hour ago still works');
SELECT is(atk.run(atk.owner(901), 'UPDATE public.staff SET login_valid_from = NULL WHERE id_business = 901'), '42501', 'S09 a login cannot clear login_valid_from itself');
-- S09 the time of a logout (0221): only the shop PC gives one (app.login_now, its clock corrected by the cloud's); the cloud keeps its
-- own clock, whatever a connection sets. Why: an old time would keep a stolen login alive after the password changed
SELECT set_config('app.login_now', '2001-01-01 00:00:00+00', false);
SELECT atk.allowed(atk.owner(902), $$SELECT public.update_staff(5001, 'waiter', 'Waiter#2028', NULL, NULL)$$, 'S09 setup: a password changed on the cloud');
SELECT is((SELECT login_valid_from > now() - interval '1 minute' FROM public.staff WHERE id_business = 902 AND id = 5001), true,
  'S09 the cloud dates it with its own clock, never with a time a connection set');
SELECT set_config('app.login_now', '', false);
SELECT is(has_function_privilege('authenticated', 'public.fn_login_time()', 'EXECUTE'), false, 'S09 no login calls fn_login_time');
-- S09 GUARDS: every function that saves a password or username sets login_valid_from; every reader of a staff login checks the token
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~* 'update\s+public\.staff\s+set[^;]*(password_hash|username)' AND p.prosrc !~ 'login_valid_from'), NULL,
  'S09 GUARD every function that changes a password or username logs the old devices out');
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~* 'set[^;]*login_valid_from\s*=' AND p.prosrc !~ 'fn_login_time\('), NULL,
  'S09 GUARD every function that logs devices out dates it with fn_login_time (the shop PC''s corrected time), never now()');
SELECT is((SELECT string_agg(f, ', ') FROM unnest(ARRAY['fn_staff_login', 'fn_rls_staff_business', 'fn_rls_staff_business_with']) f
            WHERE NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = f AND prosrc ~ 'fn_staff_token_stale\(')), NULL,
  'S09 GUARD the staff login check and both RLS helpers refuse a stale token');

-- S10 (0064): PASSWORD HASH RULE. No app or Supabase role reads password_hash; the functions read it as their owner.
-- supabase_auth_admin exists only on Supabase (run with `run.sh dev`); elsewhere its two tests are skipped.
SELECT is((SELECT string_agg(r, ', ' ORDER BY r) FROM unnest(ARRAY['anon', 'authenticated', 'authenticator', 'service_role', 'supabase_auth_admin',
            'fasolya_login', 'fasolya_local_server']) r
           WHERE CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN has_column_privilege(r, 'public.staff', 'password_hash', 'SELECT') ELSE false END), NULL,
  'S10 GUARD no app or Supabase role can read password_hash');
-- the migration login may not act as supabase_auth_admin on Supabase, so its rights are read from the catalog
SELECT CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin')
  THEN is((SELECT string_agg(c.relname, ', ' ORDER BY c.relname) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
            AND has_table_privilege('supabase_auth_admin', c.oid, 'SELECT')), NULL, 'S10 Supabase''s login role reads no table of ours')
  ELSE skip('S10 no supabase_auth_admin here (not Supabase)') END;
SELECT CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin')
  THEN ok(has_function_privilege('supabase_auth_admin', 'public.custom_access_token_hook(jsonb)', 'EXECUTE')
          AND has_schema_privilege('supabase_auth_admin', 'public', 'USAGE')
          AND (SELECT prosecdef FROM pg_proc WHERE oid = 'public.custom_access_token_hook(jsonb)'::regprocedure),
          'S10 allowed: Supabase''s login role still runs the token hook, which reads staff as its owner')
  ELSE skip('S10 no supabase_auth_admin here (not Supabase)') END;

SELECT * FROM finish();
ROLLBACK;
