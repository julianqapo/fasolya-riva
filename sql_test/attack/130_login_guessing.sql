-- sql_test/attack/130_login_guessing.sql — guessing one username from many addresses on the shop's own network (0397, LOGIN TRY
-- LIMIT RULE point 7). There anyone takes a new address after every 5 tries, so the username itself is slowed to one try a
-- minute, except on a tablet that same person uses, known by its address or by its own name (0400: W11, W12). The attack
-- suite's database is a cloud one, so each part says which server it plays (app.origin). Before 0397 the 21st guess was answered like the first, from every new address.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- p_device: the tablet's own name (0400); without it the login server sent none
CREATE FUNCTION pg_temp.login(p_slug text, p_user text, p_pass text, p_ip text, p_device text DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val('{"role":"fasolya_login"}', format('SELECT public.check_staff_password(%L, %L, %L, %L::inet, %L)', p_slug, p_user, p_pass, p_ip, p_device)) $f$;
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

-- W11: the tablet is known by its own name too (0400). The router gives the waiter's tablet a new address while somebody
--      guesses his username: it logs in at once. Before 0400 it was slowed, for as long as the guesser took each minute's try
DELETE FROM public.login_attempt;
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.20', 'waiters-tablet-0123456789') ->> 'ok', 'true', 'W11 allowed: the waiter logs in on his tablet, which says its name');
SELECT is((SELECT device FROM public.login_attempt WHERE succeeded), encode(sha256('waiters-tablet-0123456789'::bytea), 'hex'), 'W11 only the name''s fingerprint is kept');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.login_attempt WHERE to_jsonb(login_attempt)::text ~ 'waiters-tablet'), 'W11 never the name itself');
SELECT is(pg_temp.guess('atk-rest', 'waiter', '10.26.0', 20), 'WRONG_LOGIN', 'W11 20 guesses at the waiter');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.77') ->> 'code', 'LOGIN_SLOWED', 'W11 a new address with no name is slowed');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.77', 'another-tablet-0123456789') ->> 'code', 'LOGIN_SLOWED', 'W11 and with a name the waiter never logged in with');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.77', 'waiters-tablet-0123456789') ->> 'ok', 'true', 'W11 allowed: his own tablet at a new address logs in at once');
SELECT is((SELECT host(ip) FROM public.login_attempt WHERE username = 'waiter' AND succeeded), '192.168.1.77', 'W11 one row per person and tablet, with its last address');
-- the name opens nothing by itself: a wrong password is wrong, and the tablet keeps its own limit of 5 (point 2)
SELECT is(string_agg(DISTINCT pg_temp.login('atk-rest', 'waiter', 'Guess#' || g, '192.168.1.77', 'waiters-tablet-0123456789') ->> 'code', ','), 'WRONG_LOGIN', 'W11 5 wrong tries on his own tablet') FROM generate_series(1, 5) g;
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.77', 'waiters-tablet-0123456789') ->> 'code', 'LOGIN_BLOCKED', 'W11 it is blocked like any address');
-- nor does the waiter's tablet earn guesses at somebody else's login
SELECT is(pg_temp.guess('atk-rest', 'boss', '10.27.0', 20), 'WRONG_LOGIN', 'W11 20 guesses at the owner''s POS login');
SELECT is(pg_temp.login('atk-rest', 'boss', 'Boss#2026', '192.168.1.78', 'waiters-tablet-0123456789') ->> 'code', 'LOGIN_SLOWED', 'W11 the waiter''s tablet is not one the owner uses');

-- two tablets share the username "waiter" and the router swaps their addresses: both stay known. (Deleting a right login by
-- its address alone would forget the second tablet as soon as the first logs in at its old address.)
DELETE FROM public.login_attempt;
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.40', 'tablet-at-the-bar-0123456') ->> 'ok', 'true', 'W11 allowed: the bar''s tablet logs in as waiter');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.41', 'tablet-at-the-door-012345') ->> 'ok', 'true', 'W11 allowed: the door''s tablet too');
SELECT is(pg_temp.guess('atk-rest', 'waiter', '10.28.0', 20), 'WRONG_LOGIN', 'W11 20 guesses at the waiter');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.41', 'tablet-at-the-bar-0123456') ->> 'ok', 'true', 'W11 allowed: the bar''s tablet at the door''s old address');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.40', 'tablet-at-the-door-012345') ->> 'ok', 'true', 'W11 allowed: and the door''s tablet at the bar''s old address');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE succeeded)::int, 2, 'W11 still one row per tablet');
-- a tablet that kept no name before and has one now: its nameless row makes room
DELETE FROM public.login_attempt;
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.42') ->> 'ok', 'true', 'W11 allowed: a tablet that says no name');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.42', 'tablet-with-a-name-012345') ->> 'ok', 'true', 'W11 allowed: the same tablet, now with a name');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE succeeded)::int, 1, 'W11 one row, not two');

-- W12: what is not a name counts as none (never an error, a login must not fail for it), and the table takes only a fingerprint
DELETE FROM public.login_attempt;
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.30', d) ->> 'ok', 'true', 'W12 allowed: a login with ' || what)
  FROM (VALUES ('short', 'a name too short'), (repeat('x', 65), 'a name too long'), ('a name with spaces!!', 'odd characters'), ('', 'an empty name')) v(d, what);
SELECT is((SELECT count(*) FROM public.login_attempt WHERE device IS NOT NULL)::int, 0, 'W12 none of them is kept');
SELECT is(atk.run(jsonb_build_object('role', current_user), $$INSERT INTO public.login_attempt (ip, organization_slug, username, succeeded, device) VALUES ('10.0.0.1', 'atk-rest', 'waiter', true, 'waiters-tablet-0123456789')$$), '23514', 'W12 the table refuses a name that is no fingerprint');
SELECT is(atk.run(jsonb_build_object('role', current_user), format($$INSERT INTO public.login_attempt (ip, organization_slug, username, device) VALUES ('10.0.0.1', 'atk-rest', 'waiter', %L)$$, repeat('a', 64))), '23514', 'W12 and one on a wrong try');
SELECT is(atk.run(r, $$SELECT public.check_staff_password('atk-rest', 'waiter', 'Waiter#2026', '192.168.1.30', 'waiters-tablet-0123456789')$$), '42501', 'W12 no login may call the check itself: ' || d)
  FROM (VALUES (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'a customer'), (atk.anon(), 'anon')) v(r, d);

-- W10: the cloud is as it was: only the address counts, and no right login is kept (also where app.origin is empty, hosted Supabase)
SET LOCAL app.origin = 'cloud';
DELETE FROM public.login_attempt;
SELECT is(pg_temp.guess('atk-rest', 'waiter', '10.25.0', 40), 'WRONG_LOGIN', 'W10 cloud: 40 guesses from 8 addresses');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.25.1.1') ->> 'ok', 'true', 'W10 cloud: the waiter on his phone, at a new address, is not slowed');
SET LOCAL app.origin = '';
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.25.1.2') ->> 'ok', 'true', 'W10 hosted Supabase: the same');
SELECT is(pg_temp.login('atk-rest', 'waiter', 'Waiter#2026', '10.25.1.3', 'waiters-tablet-0123456789') ->> 'ok', 'true', 'W10 a tablet''s name changes nothing there');
SELECT is((SELECT count(*) FROM public.login_attempt WHERE succeeded OR device IS NOT NULL)::int, 0, 'W10 the cloud keeps no address and no tablet of a right login');

SELECT * FROM finish();
ROLLBACK;
