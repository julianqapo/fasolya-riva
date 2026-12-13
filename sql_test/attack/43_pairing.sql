-- sql_test/attack/43_pairing.sql — pairing a shop PC (0159, 0213; SERVER APPROVAL RULE, SHOP PC SECRET RULE, TOKEN SIGNING RULE
-- b). The signing function's check hands cloud logins only to the business's active PC, known by its secret alone; says "waiting"
-- to the PC the owner has not answered, and the same "not active" to everything else; only the login checker's role may ask it.
-- Nobody else can be that PC: not with its id from the Log, not with a staff login, not by asking for another business. The
-- owner's Shop PC card shows who asked and when; nobody else reads it.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.pc(p_secret text) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val('{"role":"fasolya_login"}', format('SELECT public.check_local_server(%L)', p_secret)) $f$;
CREATE FUNCTION pg_temp.ask(p_login jsonb, p_secret text, p_label text) RETURNS text LANGUAGE sql AS
  $f$ SELECT atk.allowed(p_login, format('SELECT public.request_local_server(%L)', p_secret), p_label) $f$;

-- P01 901's PC asks, the owner approves it: it gets its business, link name, type and mode from its secret alone
SELECT pg_temp.ask(atk.staff(901, 5001), atk.secret('riva'), 'P01 setup: a waiter asks from 901''s PC');
SELECT atk.allowed(atk.owner_email(901), format('SELECT public.approve_local_server(%L)', atk.pc('riva')), 'P01 setup: the owner approves it');
SELECT is(pg_temp.pc(atk.secret('riva')) - 'switch_requested_to',
  jsonb_build_object('ok', true, 'id_business', 901, 'slug', 'atk-rest', 'type', 'restaurant', 'id_local_server', atk.pc('riva'),
    'sync_type', (SELECT sync_type FROM public.business WHERE id = 901)),
  'P01 the active PC is told its business, its link name, its type and its mode');
-- P02 a PC that asked waits for the owner, and is told who asked and when (it keeps no file about it)
SELECT pg_temp.ask(atk.staff(902, 5001), atk.secret('clinic'), 'P02 setup: a waiter asks from a new PC');
SELECT is(pg_temp.pc(atk.secret('clinic')) - 'asked_at', '{"ok": false, "code": "SERVER_NOT_APPROVED", "slug": "atk-clinic", "asked_by": "waiter"}',
  'P02 it waits for the owner');
SELECT ok(pg_temp.pc(atk.secret('clinic')) ->> 'asked_at' IS NOT NULL, 'P02 and since when');
-- P03 anything else gets the same "not active": a PC nobody asked for, the PC switched off before, no secret, a wrong shape
SELECT is(pg_temp.pc(s), '{"ok": false, "code": "SERVER_NOT_ACTIVE"}', 'P03 ' || n)
  FROM (VALUES (atk.secret('nobody'), 'a PC nobody asked for'), (NULL, 'no secret'), ('', 'an empty one'),
               (atk.secret('riva') || 'A', 'one letter too many'), (E'\n' || atk.secret('riva'), 'a line break before it'),
               (atk.secret('riva') || E'\n', 'a line break after it'), (upper(atk.secret('riva')), 'its letters in capitals')) v(s, n);
-- P04 once the owner approves another PC, the old one gets nothing more
SELECT atk.allowed(atk.owner_email(902), format('SELECT public.approve_local_server(%L)', atk.pc('clinic')), 'P04 setup: the owner approves');
SELECT is(pg_temp.pc(atk.secret('clinic')) ->> 'id_business', '902', 'P04 the approved PC is active');
SELECT pg_temp.ask(atk.staff(902, 5001), atk.secret('clinic 2'), 'P04 setup: a newer PC asks');
SELECT is(pg_temp.pc(atk.secret('clinic')) ->> 'ok', 'true', 'P04 the old one works on while the new one waits');
SELECT atk.allowed(atk.owner_email(902), format('SELECT public.approve_local_server(%L)', atk.pc('clinic 2')), 'P04 setup: the owner approves the newer one');
SELECT is(pg_temp.pc(atk.secret('clinic')) ->> 'code', 'SERVER_NOT_ACTIVE', 'P04 the old one is refused');
-- P05 only the login checker's role may ask: no login, no customer, no PC
SELECT is(atk.run(r, format('SELECT public.check_local_server(%L)', atk.secret('riva'))), '42501',
  'P05 refused for ' || coalesce(r ->> 'login_kind', r ->> 'role'))
  FROM unnest(ARRAY[atk.owner(901), atk.cust(atk.c(1)), atk.server(901, 'server', atk.pc('riva')), atk.anon()]) r;

-- P06 the owner's Shop PC card: the waiting PC with who asked and when
SELECT pg_temp.ask(atk.staff(901, 5001), atk.secret('riva 2'), 'P06 setup: the waiter asks for 901');
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'pending' ->> 'requested_by', 'waiter', 'P06 the owner sees who asked');
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'pending' ->> 'id', atk.pc('riva 2')::text,
  'P06 and which PC, to approve exactly that one');
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') ->> 'has_server', 'true', 'P06 the active PC keeps working meanwhile');
-- P07 nobody else reads it: staff with every permission, a customer, a PC
SELECT is(atk.run(r, 'SELECT public.get_local_server_status()'), c, 'P07 refused: ' || coalesce(r ->> 'login_kind', r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.staff(901, 5001), 'NO_PERMISSION'),
               (atk.server(901, 'server', atk.pc('riva')), 'NO_PERMISSION'), (atk.anon(), '42501')) v(r, c);
-- P08 it writes nothing
SELECT atk.allowed(atk.owner(901), 'SELECT public.get_local_server_status()', 'P08 a read');

-- P09 SHOP PC SECRET RULE: the cloud and the PC make the same id from a secret (the same pair in shop-pc/server/src/start/pairing.test.ts)
SELECT is(public.fn_shop_pc_id('fasolya-test-secret-of-a-shop-pc-0123456789'), 'd7517a10-450f-1622-0f55-1471fa898376'::uuid, 'P09 one secret, one id, on both sides');
SELECT is(atk.run(r, $$SELECT public.fn_shop_pc_id('x')$$), '42501', 'P09 no login may call it')
  FROM unnest(ARRAY[atk.owner(901), atk.cust(atk.c(1)), atk.anon()]) r;
-- P10 its id, which staff with view_reports read in the Log, opens nothing: not as the secret, not in any shape of it
SELECT is(pg_temp.pc(s) ->> 'code', 'SERVER_NOT_ACTIVE', 'P10 the id sent as the secret: ' || n)
  FROM (VALUES (atk.pc('riva')::text, 'as it is'), (replace(atk.pc('riva')::text, '-', ''), 'without its dashes'),
               (rpad(replace(atk.pc('riva')::text, '-', ''), 43, '0'), 'filled up to a secret''s length')) v(s, n);
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.request_local_server(%L)', atk.pc('riva 2')), 'INVALID_VALUE',
  'P10 nor can it be asked for as a PC');
-- P11 another machine, with the login of a staff member who may do everything, only waits: the PC the owner approved keeps its logins
SELECT pg_temp.ask(atk.staff(901, 5003), atk.secret('thief'), 'P11 setup: a staff member asks from their own laptop');
SELECT is(pg_temp.pc(atk.secret('thief')) ->> 'code', 'SERVER_NOT_APPROVED', 'P11 the laptop gets no login');
SELECT is(pg_temp.pc(atk.secret('riva')) ->> 'ok', 'true', 'P11 the restaurant''s PC works on');
SELECT atk.refused(r, format('SELECT public.approve_local_server(%L)', atk.pc('thief')), c, 'P11 only the owner''s email login says yes: ' || n)
  FROM (VALUES (atk.staff(901, 5003), 'NO_PERMISSION', 'not the staff member'), (atk.owner(901), 'EMAIL_LOGIN_NEEDED', 'not the owner''s POS login'),
               (atk.server(901, 'server', atk.pc('riva')), 'NO_PERMISSION', 'not the PC itself'), (atk.owner_email(902), 'SERVER_NOT_PENDING', 'not another owner')) v(r, c, n);
SELECT atk.refused(atk.staff(901, 5003), format('UPDATE public.business_sync SET id_local_server = %L WHERE id_business = 901', atk.pc('thief')), '42501',
  'P11 nor by writing the table');
-- P12 the secret is saved nowhere: not in the Log, not with the business
SELECT is((SELECT count(*) FROM public.log WHERE details::text LIKE '%' || atk.secret('riva') || '%' OR details::text LIKE '%' || atk.secret('thief') || '%')
        + (SELECT count(*) FROM public.business_sync s WHERE s::text LIKE '%' || atk.secret('riva') || '%'), 0::bigint, 'P12 no row holds it');
SELECT ok((SELECT count(*) FROM public.log WHERE details::text LIKE '%' || atk.pc('clinic 2') || '%') > 0, 'P12 the Log holds the id (cloud mode), so P10 matters');
-- P13 GUARD: no way is left that takes a PC's id where its secret belongs
SELECT is((SELECT string_agg(p.oid::regprocedure::text, ', ') FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('check_local_server', 'request_local_server') AND pg_get_function_identity_arguments(p.oid) <> 'p_secret text'), NULL,
  'P13 the old inputs are gone');
-- P14 a PC waiting for two businesses (a person at two restaurants) hears of the newest; the active PC of a closed one is told so
SELECT pg_temp.ask(atk.staff(902, 5001), atk.secret('two'), 'P14 setup: one PC asks for 902');
UPDATE public.business_sync SET pending_requested_at = now() - interval '1 hour' WHERE id_business = 902;
SELECT pg_temp.ask(atk.staff(903, 5001), atk.secret('two'), 'P14 setup: and then for 903');
SELECT is(pg_temp.pc(atk.secret('two')) ->> 'slug', (SELECT organization_slug::text FROM public.business WHERE id = 903), 'P14 it hears of the newest');
UPDATE public.business SET closed_at = now() WHERE id = 901;
SELECT is(pg_temp.pc(atk.secret('riva')), '{"ok": false, "code": "BUSINESS_CLOSED"}', 'P14 a closed business''s PC is told so');

SELECT * FROM finish();
ROLLBACK;
