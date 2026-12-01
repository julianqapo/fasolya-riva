-- sql_test/attack/45_shop_pc_report.sql — the shop PC tells the cloud how it is doing, for the owner's Shop PC card (0163,
-- 0164): its first copy's progress, then its changes waiting; the card shows them, and OUT_OF_TOUCH / STUCK when the PC has
-- been silent, or its changes have stopped arriving, for 30 minutes. Only the business's active PC reports, only while the
-- business is hybrid, only numbers that can be true; the table itself refuses any other (DATABASE IS THE GATE).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc, atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901') AS sync,
       atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead') AS old_pc \gset
CREATE TEMP TABLE card AS SELECT NULL::jsonb AS v;
-- the owner's card as get_local_server_status answers it
CREATE FUNCTION pg_temp.card() RETURNS jsonb LANGUAGE sql AS $$ SELECT atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') $$;

-- R01 a business in cloud mode has no shop PC copy or queue to report
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;
SELECT atk.refused(:'pc', 'SELECT public.report_local_server(0, 100, NULL)', 'SYNC_NOT_HYBRID', 'R01 not in cloud mode');
UPDATE public.business_sync SET switch_requested_to = 'hybrid', switch_requested_at = now() WHERE id_business = 901;   -- as request_mode_switch does
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('freeze_for_hybrid')$$, 'R01 setup: the owner switched, the cloud is frozen');

-- R02 the copy: the PC says how far it is, and the owner's card shows the same numbers
SELECT atk.allowed(:'pc', 'SELECT public.report_local_server(1380, 3000, NULL)', 'R02 the copy''s progress');
SELECT is(pg_temp.card() -> 'copy', '{"rows": 1380, "to_copy": 3000}'::jsonb, 'R02 the card shows 1,380 of 3,000');
SELECT ok(pg_temp.card() ->> 'pc_seen_at' IS NOT NULL, 'R02 and that the PC was just in touch');
SELECT is(pg_temp.card() ->> 'sync_problem', NULL, 'R02 no problem while switching');
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(3000, 3000, NULL)', 'R02 the sync login may report too: the copy is done');
SELECT is(pg_temp.card() -> 'copy', 'null'::jsonb, 'R02 a finished copy is no longer shown as under way');

-- R03 numbers that cannot be true are refused, and nothing is saved
SELECT atk.refused(:'pc', format('SELECT public.report_local_server(%s, %s, %s)', a, b, c), 'INVALID_VALUE', 'R03 refused: ' || d)
  FROM (VALUES ('-1', '10', 'NULL', 'negative rows copied'), ('11', '10', 'NULL', 'more copied than to copy'),
               ('5', 'NULL', 'NULL', 'rows copied without the rows to copy'), ('NULL', '5', 'NULL', 'rows to copy alone'),
               ('NULL', 'NULL', 'NULL', 'nothing at all'), ('NULL', 'NULL', '-1', 'negative changes waiting'),
               ('-5', '-1', 'NULL', 'both negative')) v(a, b, c, d);

-- R04 nobody else reports: a replaced PC, the owner, staff, a customer, anon, another business's PC
SELECT is(atk.run(:'old_pc', 'SELECT public.report_local_server(NULL, NULL, 0)'), 'SERVER_REPLACED', 'R04 a replaced PC');
SELECT is(atk.run(r, 'SELECT public.report_local_server(NULL, NULL, 0)'), c, 'R04 refused: ' || coalesce(r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION'), (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.cust(atk.c(1)), 'NO_PERMISSION'),
               (atk.anon(), '42501')) v(r, c);
SELECT is(atk.run(atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.report_local_server(NULL, NULL, 0)'),
  'SERVER_REPLACED', 'R04 901''s PC id on 902 is not 902''s PC');
SELECT is((SELECT unsent_count FROM public.business_sync WHERE id_business = 902), NULL::integer, 'R04 902 untouched');

-- R05 the table itself refuses an impossible report written straight into it, past the function
SELECT throws_ok($$UPDATE public.business_sync SET copy_rows = 4000, copy_total = 3000, copy_reported_at = now() WHERE id_business = 901$$,
  '23514', NULL, 'R05 more copied than to copy');
SELECT throws_ok($$UPDATE public.business_sync SET copy_rows = 5, copy_total = NULL WHERE id_business = 901$$, '23514', NULL,
  'R05 half a copy report');
SELECT throws_ok($$UPDATE public.business_sync SET unsent_count = -2, unsent_reported_at = now() WHERE id_business = 901$$, '23514', NULL,
  'R05 a negative count');
SELECT throws_ok($$UPDATE public.business_sync SET unsent_count = 3, unsent_reported_at = NULL WHERE id_business = 901$$, '23514', NULL,
  'R05 a count without its time');

-- R06 after the switch: the changes waiting, and the card's two warnings
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('hybrid_started')$$, 'R06 setup: the switch is done');
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(NULL, NULL, 3)', 'R06 3 changes wait on the PC');
SELECT is((pg_temp.card() ->> 'unsent')::int, 3, 'R06 the card shows 3 waiting');
SELECT is(pg_temp.card() ->> 'sync_problem', NULL, 'R06 just reported: no problem yet');
-- silent for 31 minutes: no internet, or the PC is off
UPDATE public.business_sync SET unsent_reported_at = now() - interval '31 minutes', copy_reported_at = now() - interval '40 minutes',
       server_approved_at = now() - interval '2 hours', switch_requested_at = now() - interval '2 hours' WHERE id_business = 901;
SELECT is(pg_temp.card() ->> 'sync_problem', 'OUT_OF_TOUCH', 'R06 OUT_OF_TOUCH: the PC has not reached the cloud for 30 minutes');
-- in touch, but 3 changes have waited 30 minutes with none arriving (the cloud refuses a row)
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(NULL, NULL, 3)', 'R06 the PC reports again');
UPDATE public.business_sync SET last_synced_at = now() - interval '45 minutes' WHERE id_business = 901;
SELECT is(pg_temp.card() ->> 'sync_problem', 'STUCK', 'R06 STUCK: changes wait and none has arrived for 30 minutes');
UPDATE public.business_sync SET last_synced_at = now() WHERE id_business = 901;
SELECT is(pg_temp.card() ->> 'sync_problem', NULL, 'R06 they arrive again: no problem');
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(NULL, NULL, 0)', 'R06 nothing waiting');
UPDATE public.business_sync SET last_synced_at = now() - interval '3 days' WHERE id_business = 901;
SELECT is(pg_temp.card() ->> 'sync_problem', NULL, 'R06 nothing waiting and nothing sent for days is fine: nothing changed');

-- R08 the photos after the tables (0182, 0183): the card shows them while they move, as their own bar, then not at all
UPDATE public.business_sync SET unsent_reported_at = now() - interval '40 minutes', copy_reported_at = now() - interval '40 minutes' WHERE id_business = 901;
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(NULL, NULL, NULL, 120, 300, 0, 0)', 'R08 the PC: 120 of 300 photos fetched');
SELECT is(pg_temp.card() -> 'photos', '{"fetched": 120, "to_fetch": 300, "sent": 0, "to_send": 0}'::jsonb, 'R08 the card shows 120 of 300');
SELECT is(pg_temp.card() ->> 'sync_problem', NULL, 'R08 a photo report is the PC in touch too');
SELECT atk.allowed(:'pc', 'SELECT public.report_local_server(NULL, NULL, 2, 300, 300, 1, 3)', 'R08 all fetched, 1 of 3 new ones sent, 2 changes waiting');
SELECT is(pg_temp.card() -> 'photos', '{"fetched": 300, "to_fetch": 300, "sent": 1, "to_send": 3}'::jsonb, 'R08 still shown: photos still to send');
SELECT is((pg_temp.card() ->> 'unsent')::int, 2, 'R08 and the changes waiting, in the same report');
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(NULL, NULL, NULL, 300, 300, 3, 3)', 'R08 all done');
SELECT is(pg_temp.card() -> 'photos', 'null'::jsonb, 'R08 done: no photo bar');
SELECT is((pg_temp.card() ->> 'unsent')::int, 2, 'R08 a photo report leaves the changes waiting as they were');
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(NULL, NULL, 0)', 'R08 a PC still on the older version reports with three inputs');
SELECT atk.refused(:'pc', format('SELECT public.report_local_server(NULL, NULL, NULL, %s, %s, %s, %s)', a, b, c, d), 'INVALID_VALUE', 'R08 refused: ' || w)
  FROM (VALUES ('301', '300', '0', '0', 'more fetched than to fetch'), ('-1', '300', '0', '0', 'negative fetched'),
               ('0', '0', '4', '3', 'more sent than to send'), ('0', '0', '0', '-1', 'negative to send'),
               ('5', '10', 'NULL', 'NULL', 'half the photo counts'), ('NULL', '10', '0', '0', 'no photos fetched'),
               ('NULL', 'NULL', '1', '1', 'only the sent ones')) v(a, b, c, d, w);
SELECT is((SELECT photos_fetched FROM public.business_sync WHERE id_business = 901), 300, 'R08 a refused report saved nothing');
SELECT is((SELECT photos_reported_at FROM public.business_sync WHERE id_business = 902), NULL::timestamptz, 'R08 902 untouched');
SELECT throws_ok($$UPDATE public.business_sync SET photos_fetched = 400, photos_to_fetch = 300 WHERE id_business = 901$$, '23514', NULL,
  'R08 the table refuses more photos fetched than to fetch');
SELECT throws_ok($$UPDATE public.business_sync SET photos_sent = NULL WHERE id_business = 901$$, '23514', NULL, 'R08 and half a photo report');

-- R07 a newly approved PC starts clean: the old PC's numbers are not shown as its own
UPDATE public.business_sync SET server_approved_at = now() + interval '1 second' WHERE id_business = 901;
SELECT is(pg_temp.card() -> 'unsent', 'null'::jsonb, 'R07 an older PC''s count is not the new one''s');
SELECT is(pg_temp.card() -> 'pc_seen_at', 'null'::jsonb, 'R07 nor its last report');

SELECT * FROM finish();
ROLLBACK;
