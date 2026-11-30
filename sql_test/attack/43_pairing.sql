-- sql_test/attack/43_pairing.sql — pairing a shop PC (0159; SERVER APPROVAL RULE, TOKEN SIGNING RULE b). The signing
-- function's check hands cloud logins only to the business's active PC, says "waiting" to the PC the owner has not answered,
-- and the same "not active" to everything else, a replaced PC and a made-up link name alike; only the login checker's role
-- may ask it. The owner's Shop PC card shows who asked and when; nobody else reads it.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.pc(p_slug text, p_id uuid) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val('{"role":"fasolya_login"}', format('SELECT public.check_local_server(%L, %L::uuid)', p_slug, p_id)) $f$;

-- P01 the active PC of 901 gets its business, type and mode
SELECT is(pg_temp.pc('atk-rest', 'bbbbbbbb-0000-4000-8000-000000000901') - 'switch_requested_to',
  jsonb_build_object('ok', true, 'id_business', 901, 'type', 'restaurant', 'sync_type', (SELECT sync_type FROM public.business WHERE id = 901)),
  'P01 the active PC is told its business, its type and its mode');
-- P02 a PC that asked waits for the owner
SELECT atk.allowed(atk.staff(902, 5001), $$SELECT public.request_local_server('cccccccc-0000-4000-8000-000000000902')$$, 'P02 setup: a waiter asks from a new PC');
SELECT is(pg_temp.pc('atk-clinic', 'cccccccc-0000-4000-8000-000000000902') ->> 'code', 'SERVER_NOT_APPROVED', 'P02 it waits for the owner');
-- P03 anything else gets the same "not active": another PC, another business's PC, a made-up link name, no id
SELECT is(pg_temp.pc('atk-rest', 'bbbbbbbb-0000-4000-8000-00000000dead') ->> 'code', 'SERVER_NOT_ACTIVE', 'P03 a replaced PC');
SELECT is(pg_temp.pc('atk-clinic', 'bbbbbbbb-0000-4000-8000-000000000901') ->> 'code', 'SERVER_NOT_ACTIVE', 'P03 another business''s PC');
SELECT is(pg_temp.pc('no-such-place', 'bbbbbbbb-0000-4000-8000-000000000901') ->> 'code', 'SERVER_NOT_ACTIVE', 'P03 a made-up link name');
SELECT is(pg_temp.pc('atk-rest', NULL) ->> 'code', 'SERVER_NOT_ACTIVE', 'P03 no id');
-- P04 once the owner approves another PC, the old one gets nothing more
SELECT atk.allowed(atk.owner_email(902), $$SELECT public.approve_local_server('cccccccc-0000-4000-8000-000000000902')$$, 'P04 setup: the owner approves');
SELECT is(pg_temp.pc('atk-clinic', 'cccccccc-0000-4000-8000-000000000902') ->> 'ok', 'true', 'P04 the approved PC is active');
-- P05 only the login checker's role may ask: no login, no customer, no PC
SELECT is(atk.run(r, $$SELECT public.check_local_server('atk-rest', 'bbbbbbbb-0000-4000-8000-000000000901')$$), '42501',
  'P05 refused for ' || coalesce(r ->> 'login_kind', r ->> 'role'))
  FROM unnest(ARRAY[atk.owner(901), atk.cust(atk.c(1)), atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), atk.anon()]) r;

-- P06 the owner's Shop PC card: the waiting PC with who asked and when
SELECT atk.allowed(atk.staff(901, 5001), $$SELECT public.request_local_server('dddddddd-0000-4000-8000-000000000901')$$, 'P06 setup: the waiter asks for 901');
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'pending' ->> 'requested_by', 'waiter', 'P06 the owner sees who asked');
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'pending' ->> 'id', 'dddddddd-0000-4000-8000-000000000901',
  'P06 and which PC, to approve exactly that one');
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') ->> 'has_server', 'true', 'P06 the active PC keeps working meanwhile');
-- P07 nobody else reads it: staff with every permission, a customer, a PC
SELECT is(atk.run(r, 'SELECT public.get_local_server_status()'), c, 'P07 refused: ' || coalesce(r ->> 'login_kind', r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.staff(901, 5001), 'NO_PERMISSION'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'NO_PERMISSION'), (atk.anon(), '42501')) v(r, c);
-- P08 it writes nothing
SELECT atk.allowed(atk.owner(901), 'SELECT public.get_local_server_status()', 'P08 a read');

SELECT * FROM finish();
ROLLBACK;
