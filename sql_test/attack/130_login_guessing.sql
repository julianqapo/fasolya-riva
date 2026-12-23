-- sql_test/attack/130_login_guessing.sql — guessing one username from many addresses on the shop's own network (0397, LOGIN TRY
-- LIMIT RULE point 7). There anyone takes a new address after every 5 tries, so the username itself is slowed to one try a
-- minute, except on a tablet that same person uses. The attack suite's database is a cloud one, so each part says which
-- server it plays (app.origin). Before 0397 the 21st guess was answered like the first, from every new address.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.login(p_slug text, p_user text, p_pass text, p_ip text) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val('{"role":"fasolya_login"}', format('SELECT public.check_staff_password(%L, %L, %L, %L::inet)', p_slug, p_user, p_pass, p_ip)) $f$;
-- p_n wrong guesses at one username, a new address after every 5 (what someone on the Wi-Fi does); the different answers
CREATE FUNCTION pg_temp.guess(p_slug text, p_user text, p_net text, p_n int) RETURNS text LANGUAGE sql AS
  $f$ SELECT string_agg(DISTINCT pg_temp.login(p_slug, p_user, 'Guess#' || g, p_net || '.' || (1 + (g - 1) / 5)) ->> 'code', ',') FROM generate_series(1, p_n) g $f$;
-- the clock: everything saved so far happened p_ago earlier
CREATE FUNCTION pg_temp.pass(p_ago interval) RETURNS void LANGUAGE sql AS $f$ UPDATE public.login_attempt SET failed_at = failed_at - p_ago $f$;
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff(5001, 'waiter', 'Waiter#2026', NULL, NULL)$$, 'W00 setup: the waiter''s password');
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff(5004, 'suspended', 'Susp#2026', NULL, NULL)$$, 'W00 setup: the suspended member''s password');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_owner_pos_login('boss', 'Boss#2026')$$, 'W00 setup: the owner''s POS login');
DELETE FROM public.login_attempt;

-- W01: the shop PC. The waiter logs in on his tablet, the owner on hers
SET LOCAL app.origin = 'local';
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.20') ->> 'ok', 'true', 'W01 allowed: the waiter logs in on his tablet');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.20') ->> 'ok', 'true', 'W01 allowed: and again');
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '192.168.1.21') ->> 'ok', 'true', 'W01 allowed: the owner logs in on hers');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE succeeded)::int, 2, 'W01 one row per person and tablet, the last login only');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.login_attempt WHERE to_jsonb(login_attempt)::text ~ '#2026'), 'W01 no password is kept');

-- W02: 20 guesses at the waiter from 4 addresses; the 21st is slowed from any new address, even with the right password
SELECT is(pg_temp.guess('atk-rest', 'waiter', '10.20.0', 20), 'WRONG_LOGIN', 'W02 the first 20 wrong tries are answered');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Guess#21', '10.20.1.1') ->> 'code', 'LOGIN_SLOWED', 'W02 the 21st, from a new address, is slowed');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.20.1.2') ->> 'code', 'LOGIN_SLOWED', 'W02 also with the right password: the answer tells a guesser nothing');
SELECT is((pg_temp.login('atk-rest', ' WAITER ', 'x', '10.20.1.3') ->> 'retry_after')::timestamptz, now() + interval '1 minute', 'W02 capitals and spaces do not help, and it says when to try again');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE username = 'waiter' AND NOT succeeded)::int, 20, 'W02 slowed tries are not saved, so they never make the wait longer');

-- W03: nobody else is slowed
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.20') ->> 'ok', 'true', 'W03 the waiter on the tablet he uses logs in at once');
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '10.20.1.4') ->> 'ok', 'true', 'W03 another username is not slowed, on a new tablet too');
SELECT is(pg_temp.login('atk-clinic', 'waiter', 'x', '10.20.1.5') ->> 'code', 'WRONG_LOGIN', 'W03 the same username at another business is not slowed');

-- W04: a member of the team earns no extra guesses by logging in as himself
SELECT is(pg_temp.guess('atk-rest', 'boss', '10.21.0', 20), 'WRONG_LOGIN', 'W04 20 guesses at the owner''s POS login');
SELECT is(pg_temp.login('atk-rest', 'boss', 'Guess#21', '192.168.1.20') ->> 'code', 'LOGIN_SLOWED', 'W04 from the waiter''s own tablet, where he is logged in: slowed all the same');
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '192.168.1.21') ->> 'ok', 'true', 'W04 the owner on her own tablet is not slowed');

-- W05: the tablet a person uses still has its own limit (point 2)
SELECT is(string_agg(DISTINCT pg_temp.login('atk-rest', 'waiter', 'Guess#' || g, '192.168.1.20') ->> 'code', ','), 'WRONG_LOGIN', 'W05 5 wrong tries on his own tablet') FROM generate_series(1, 5) g;
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.20') ->> 'code', 'LOGIN_BLOCKED', 'W05 it is blocked like any address');

-- W06: one try a minute, whoever takes it
SELECT pg_temp.pass(interval '61 seconds');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Guess#22', '10.20.2.1') ->> 'code', 'WRONG_LOGIN', 'W06 a minute later one try is answered');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Guess#23', '10.20.2.2') ->> 'code', 'LOGIN_SLOWED', 'W06 the next waits another minute');
SELECT pg_temp.pass(interval '61 seconds');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.20.2.3') ->> 'ok', 'true', 'W06 allowed: the waiter on a new tablet, after his minute');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.20.2.3') ->> 'ok', 'true', 'W06 and from then on it is a tablet he uses');
SELECT pg_temp.pass(interval '16 minutes');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.20.2.4') ->> 'ok', 'true', 'W06 15 minutes after the guessing nothing is slowed any more');

-- W07: what does not make a tablet one a person uses
DELETE FROM public.login_attempt;
SELECT is(pg_temp.login('atk-rest', 'suspended', 'Susp#2026', '192.168.1.22') ->> 'code', 'STAFF_INACTIVE', 'W07 a suspended member with the right password');
SELECT is((SELECT count(*) FROM public.login_attempt)::int, 0, 'W07 leaves no "right login" row');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.20') ->> 'ok', 'true', 'W07 the waiter logs in, then does not come for 8 days');
SELECT pg_temp.pass(interval '8 days');
SELECT is(pg_temp.guess('atk-rest', 'waiter', '10.22.0', 20), 'WRONG_LOGIN', 'W07 20 guesses');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.20') ->> 'code', 'LOGIN_SLOWED', 'W07 a login older than 7 days no longer counts');
SELECT is(public.cleanup_login_attempts(), 1, 'W07 and the nightly cleanup deletes it, not the wrong tries of today');

-- W08: a username nobody has is slowed the same way, so the answer never tells whether it exists
SELECT is(pg_temp.guess('atk-rest', 'ghost', '10.23.0', 20), 'WRONG_LOGIN', 'W08 20 guesses at a username nobody has');
SELECT is(pg_temp.login('atk-rest', 'ghost', 'x', '10.23.1.1') ->> 'code', 'LOGIN_SLOWED', 'W08 slowed like a real one');

-- W09: the PC's clock was a year ahead and is right again: tries saved in "the future" slow nobody
DELETE FROM public.login_attempt;
SELECT is(pg_temp.guess('atk-rest', 'waiter', '10.24.0', 20), 'WRONG_LOGIN', 'W09 20 guesses while the clock was wrong');
SELECT pg_temp.pass(interval '-1 year');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.24.1.1') ->> 'ok', 'true', 'W09 with the clock right again a new tablet logs in');

-- W10: the cloud is as it was: only the address counts, and no right login is kept (also where app.origin is empty, hosted Supabase)
SET LOCAL app.origin = 'cloud';
DELETE FROM public.login_attempt;
SELECT is(pg_temp.guess('atk-rest', 'waiter', '10.25.0', 40), 'WRONG_LOGIN', 'W10 cloud: 40 guesses from 8 addresses');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.25.1.1') ->> 'ok', 'true', 'W10 cloud: the waiter on his phone, at a new address, is not slowed');
SET LOCAL app.origin = '';
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.25.1.2') ->> 'ok', 'true', 'W10 hosted Supabase: the same');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE succeeded)::int, 0, 'W10 the cloud keeps no address of a right login');

SELECT * FROM finish();
ROLLBACK;
