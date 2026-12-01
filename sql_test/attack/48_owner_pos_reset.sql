-- sql_test/attack/48_owner_pos_reset.sql — OWNER PASSWORD FROM THE CLOUD RULE (0173, 0174): the owner of a business working
-- on its shop PC sets a new shop PC password on the cloud. Only the owner, only from a fresh email login (never a POS login,
-- never staff, a customer or the PC), only their own password, only a strong one, only while the business is hybrid; the
-- hash reaches only the business's active PC (get_sync_position), never a login; the PC's confirmation removes only that
-- request. The table refuses anything but a bcrypt hash with its time, written straight into it. The shop PC's own step
-- (apply_owner_pos_password, 0175, local only) is checked here to be absent; what it does, by sql_test/70_sync.sql.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901') AS sync, atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset
CREATE FUNCTION pg_temp.pos() RETURNS jsonb LANGUAGE sql AS
  $$ SELECT atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.get_sync_position()') -> 'pos_reset' $$;
-- the owner's username login, set while the business was on the cloud (needed before switching, LOCAL LOGIN RULE)
UPDATE public.staff SET username = 'owner901', password_hash = extensions.crypt('Old#Pass2026', extensions.gen_salt('bf', 4))
 WHERE id_business = 901 AND is_admin AND username IS NULL;
SELECT id AS owner, password_hash AS old_hash FROM public.staff WHERE id_business = 901 AND is_admin \gset

-- O01 a business on the cloud changes it at once with set_owner_pos_login, not through the shop PC
SELECT atk.refused(atk.owner_email(901), $$SELECT public.request_owner_pos_password('New#Pass2026')$$, 'INVALID_VALUE', 'O01 not in cloud mode');
UPDATE public.business_sync SET switch_requested_to = 'hybrid', switch_requested_at = now() WHERE id_business = 901;
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('freeze_for_hybrid')$$, 'O01 setup: frozen for the shop PC');
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('hybrid_started')$$, 'O01 setup: the shop PC took over');

-- O02 who may ask: the owner's own fresh email login only
SELECT atk.refused(r, $$SELECT public.request_owner_pos_password('New#Pass2026')$$, c, 'O02 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'REAUTH_NEEDED', 'the owner''s POS login'), (atk.owner_email(901, '11 minutes'), 'REAUTH_NEEDED', 'an email login 11 minutes old'),
               (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'), (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'),
               (:'sync'::jsonb, 'NO_PERMISSION', 'the shop PC'), (atk.anon(), '42501', 'anon')) v(r, c, d);
-- O03 a weak password is refused, and nothing is kept
SELECT atk.refused(atk.owner_email(901), format('SELECT public.request_owner_pos_password(%L)', p), 'WEAK_PASSWORD', 'O03 refused: ' || coalesce(p, 'none'))
  FROM unnest(ARRAY['short#1', 'nonumber#here', 'NoSign2026x', NULL]) p;
-- O04 allowed: kept as a bcrypt hash, the plain password nowhere
SELECT atk.allowed(atk.owner_email(901, '2 minutes', 'otp'), $$SELECT public.request_owner_pos_password('New#Pass2026')$$, 'O04 the owner asks with the email code');
SELECT is((SELECT pos_reset_hash = extensions.crypt('New#Pass2026', pos_reset_hash) FROM public.business_sync WHERE id_business = 901), true,
  'O04 the cloud keeps the hash of the new password');
SELECT is((SELECT password_hash FROM public.staff WHERE id_business = 901 AND id = :owner), :'old_hash', 'O04 the cloud copy of the owner''s row is untouched (read only)');
SELECT is((SELECT count(*) FROM public.business_sync WHERE pos_reset_hash IS NOT NULL AND id_business <> 901), 0::bigint, 'O04 no other business touched');
-- O05 only the business's active PC reads it; the owner's card says one waits, without the hash
SELECT is(pg_temp.pos() ->> 'hash', (SELECT pos_reset_hash FROM public.business_sync WHERE id_business = 901), 'O05 the shop PC receives the hash');
SELECT ok(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') ->> 'pos_reset_at' IS NOT NULL, 'O05 the owner''s card: a password waits');
SELECT ok(NOT (atk.val(atk.owner(901), 'SELECT public.get_local_server_status()')::text ~ '\$2[aby]\$'), 'O05 never the hash on the card');
SELECT is(atk.run(atk.owner(901), 'SELECT public.get_sync_position()'), 'NO_PERMISSION', 'O05 the owner cannot read the PC''s answer');
SELECT is(atk.run(atk.server(902, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.get_sync_position()'), 'SERVER_REPLACED',
  'O05 nor another business''s PC under 901''s PC id');
SELECT is(atk.val(atk.server(902, 'sync', (SELECT id_local_server FROM public.business_sync WHERE id_business = 902)), 'SELECT public.get_sync_position()') -> 'pos_reset',
  'null'::jsonb, 'O05 902''s PC sees nothing of 901''s') WHERE (SELECT id_local_server FROM public.business_sync WHERE id_business = 902) IS NOT NULL;
-- O06 the PC confirms: only that request is removed; a newer one stays
UPDATE public.business_sync SET pos_reset_at = pos_reset_at - interval '1 minute' WHERE id_business = 901;   -- asked a minute ago (one transaction has one now())
SELECT pos_reset_at AS first_at FROM public.business_sync WHERE id_business = 901 \gset
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.request_owner_pos_password('Newer#Pass2026')$$, 'O06 the owner asks again');
SELECT is(atk.val(:'sync', format('SELECT public.confirm_owner_pos_password(%L)', :'first_at')), '{"cleared": false}'::jsonb,
  'O06 the older request''s confirmation leaves the newer one');
SELECT ok(pg_temp.pos() IS NOT NULL, 'O06 the newer one still waits');
SELECT is(atk.val(:'sync', format('SELECT public.confirm_owner_pos_password(%L)', pg_temp.pos() ->> 'requested_at')), '{"cleared": true}'::jsonb, 'O06 confirmed');
SELECT is(pg_temp.pos(), 'null'::jsonb, 'O06 nothing waits any more');
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'pos_reset_at', 'null'::jsonb, 'O06 the card says so');
SELECT is(atk.run(:'sync', 'SELECT public.confirm_owner_pos_password(NULL)'), 'INVALID_VALUE', 'O06 a confirmation says which request');
SELECT is(atk.run(r, format('SELECT public.confirm_owner_pos_password(%L)', now())), c, 'O06 only the PC confirms: ' || coalesce(r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (atk.owner_email(901), 'NO_PERMISSION'), (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.cust(atk.c(1)), 'NO_PERMISSION'), (atk.anon(), '42501')) v(r, c);
-- O07 the table refuses a waiting password that is not a bcrypt hash, or one without its time, past the function
SELECT throws_ok($$UPDATE public.business_sync SET pos_reset_hash = 'New#Pass2026', pos_reset_at = now() WHERE id_business = 901$$, '23514', NULL,
  'O07 a plain password');
SELECT throws_ok($$UPDATE public.business_sync SET pos_reset_hash = extensions.crypt('x', extensions.gen_salt('bf', 4)), pos_reset_at = NULL WHERE id_business = 901$$,
  '23514', NULL, 'O07 a hash without its time');
SELECT throws_ok($$UPDATE public.business_sync SET pos_reset_hash = extensions.crypt('x', extensions.gen_salt('md5')), pos_reset_at = now() WHERE id_business = 901$$,
  '23514', NULL, 'O07 another kind of hash');
-- O08 no login reads the hash from the table itself
SELECT is(atk.run(atk.owner(901), 'SELECT pos_reset_hash FROM public.business_sync'), '42501', 'O08 the table is closed to logins');
-- O09 the shop PC's own step is not on the cloud: it takes the business as an input
SELECT is(to_regprocedure('public.apply_owner_pos_password(bigint,text,timestamptz)'), NULL, 'O09 not on the cloud');

SELECT * FROM finish();
ROLLBACK;
