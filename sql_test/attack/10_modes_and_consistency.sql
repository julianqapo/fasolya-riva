-- sql_test/attack/10_modes_and_consistency.sql — categories Q (mode switch, sync push, printing) and M01 (a failure
-- halfway saves nothing). Business 901 has active server ...0901. SWITCH FROM CLOUD TO HYBRID, SYNC BARRIER, SYNC RULES.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Q02: the owner asks for hybrid; the steps must come in order
SELECT atk.refused(atk.owner_email(901), $$SELECT public.request_mode_switch('hybrid')$$, 'INVALID_VALUE', 'Q02 hybrid without the owner''s POS login');
SELECT atk.refused(atk.owner_email(901), $$SELECT public.request_mode_switch('cloud')$$, 'INVALID_VALUE', 'Q02 switch to the mode it is already in');
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.set_owner_pos_login('boss', 'Pass#1234'), public.request_mode_switch('hybrid')$$, 'Q02 allowed: the owner asks for hybrid');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('finish_to_cloud')$$, 'INVALID_VALUE',
  'Q02 a back-to-cloud step during a switch to hybrid');
SELECT atk.refused(atk.server(901, 'server', 'cccccccc-0000-4000-8000-000000000901'), $$SELECT public.switch_step('freeze_for_hybrid')$$, 'SERVER_REPLACED',
  'Q02 a replaced server freezes the cloud');
SELECT atk.refused(atk.owner(901), $$SELECT public.switch_step('freeze_for_hybrid')$$, 'NO_PERMISSION', 'Q02 the owner''s own login runs a server step');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('hybrid_started')$$, 'INVALID_VALUE',
  'Q02 "hybrid started" before step 2 froze the cloud (both sides would take writes)');

-- Q01: pushes refused for a cloud-mode business, and a batch with one bad row saves none of it
UPDATE public.business_sync SET switch_requested_to = NULL WHERE id_business = 901;
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.apply_sync_batch('[]')$$, 'SYNC_NOT_HYBRID',
  'Q01 a push while the business is in cloud mode');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 1, 'table_name', 'place', 'op', 'upsert', 'payload', '{"id":7001,"id_business":901,"number":41,"status":"available"}'::jsonb),
    jsonb_build_object('queue_id', 2, 'table_name', 'place', 'op', 'upsert', 'payload', '{"id":7002,"id_business":901,"number":-5,"status":"available"}'::jsonb))::text),
  'SYNC_ROW_FAILED', 'Q01 the second row breaks a CHECK: the first is not saved either');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 3, 'table_name', 'place', 'op', 'upsert', 'payload', '{"id":7003,"number":42}'::jsonb))::text),
  'SYNC_WRONG_BUSINESS', 'Q01 a row with no business');
SELECT ok(atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 4, 'table_name', 'business', 'op', 'upsert', 'payload', '{"id":901,"id_business":901,"name":"Hacked"}'::jsonb))::text)) = 'ok'
  AND (SELECT name FROM public.business WHERE id = 901) = 'Attack 901', 'A06 a pushed row for a table that never syncs (business) is dropped');
SELECT is((SELECT count(*) FROM public.system_error_log WHERE id_business = 901 AND error_code = 'SYNC_TABLE_REFUSED'), 1::bigint, 'A06 and logged as critical');

-- E05: an append-only row pushed again with different values
SELECT atk.allowed(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 5, 'table_name', 'log', 'op', 'upsert', 'payload',
      '{"id":7100,"id_business":901,"table_name":"place","record_id":1,"action":"insert","details":{},"created_at":"2026-11-22T10:00:00+00:00"}'::jsonb))::text),
  'E05 setup: a log row arrives');
SELECT atk.allowed(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 5, 'table_name', 'log', 'op', 'upsert', 'payload',
      '{"id":7100,"id_business":901,"table_name":"place","record_id":1,"action":"insert","details":{},"created_at":"2026-11-22T10:00:00+00:00"}'::jsonb))::text),
  'E05 the same row again (a retry): accepted, nothing changes');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 6, 'table_name', 'log', 'op', 'upsert', 'payload',
      '{"id":7100,"id_business":901,"table_name":"place","record_id":99,"action":"delete","details":{},"created_at":"2026-11-22T10:00:00+00:00"}'::jsonb))::text),
  'SYNC_ROW_FAILED', 'E05 the same id with other values: an id collision, refused');
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;

-- Q05: the printer server marks only its own business's lines
SELECT (SELECT array_agg(id) FROM public.reservation_order WHERE id_business = 902) AS ids902 \gset
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.mark_lines_printed_cloud(%L::bigint[])', :'ids902')) ->> 'marked',
  (SELECT count(*)::text FROM public.reservation_order WHERE id_business = 901 AND id = ANY (:'ids902'::bigint[]) AND NOT is_printed),
  'Q05 the restaurant''s server sends the clinic''s line ids: only 901''s own lines with those ids are marked');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 902 AND is_printed), 0::bigint, 'Q05 no clinic line was marked printed');

-- M01: a function that fails at its last step leaves nothing behind (atk.refused compares every table)
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 100, 5000, 'cash')$$, 'BILL_UNPAID',
  'M01 close_bill saves its payment, then finds the bill unpaid: the payment is gone too');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), 5000, %L, true, 'cash', 'x')$$,
  jsonb_build_array(jsonb_build_object('id_reservation_order', (SELECT min(id) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000), 'quantity', 1),
                    jsonb_build_object('id_reservation_order', 999999, 'quantity', 1))::text), 'NOT_FOUND',
  'M01 return_items with one good and one unknown line (on an open bill): nothing saved');
-- Q05 (0047, 0048): owner security actions leave a record. A Log row where the cloud's Log takes writes (cloud mode); for
-- pairing and mode-switch requests also business_sync.server_approved_at / switch_requested_at, the record in hybrid mode.
-- Example: someone with the owner's phone pairs their own laptop at 02:00; the morning must show when.
CREATE FUNCTION pg_temp.owner_logs(b bigint, t text, k text) RETURNS bigint LANGUAGE sql AS
  $f$ SELECT count(*) FROM public.log WHERE id_business = b AND table_name = t AND details ? k
        AND id_staff = (SELECT id FROM public.staff WHERE id_business = b AND is_admin) $f$;
-- 901 made hybrid (a test setup step, as Q01 does): pairing a new PC still works (a dead PC is replaced), and is recorded on business_sync
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT pg_temp.owner_logs(901, 'business_sync', 'id_local_server') AS logs_901 \gset
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.approve_local_server('dddddddd-0000-4000-8000-000000000901')$$, 'Q05 allowed: pair a new server on a hybrid business');
SELECT ok((SELECT server_approved_at IS NOT NULL FROM public.business_sync WHERE id_business = 901), 'Q05 hybrid: the pairing time is recorded');
SELECT is(pg_temp.owner_logs(901, 'business_sync', 'id_local_server'), :logs_901::bigint, 'Q05 hybrid: no Log row on the read-only cloud copy');
-- 902 is in cloud mode: every owner action writes a Log row
SELECT atk.allowed(atk.owner_email(902), $$SELECT public.approve_local_server('dddddddd-0000-4000-8000-000000000902')$$, 'Q05 allowed: pair a server (cloud mode)');
SELECT is((SELECT details #>> '{id_local_server,new_value}' FROM public.log WHERE id_business = 902 AND table_name = 'business_sync' AND details ? 'id_local_server'),
  'dddddddd-0000-4000-8000-000000000902', 'Q05 pairing writes a Log row with the new server');
SELECT atk.allowed(atk.owner(902), $$SELECT public.set_owner_pos_login('boss2', 'Pass#1234')$$, 'Q05 allowed: the owner sets the POS login');
SELECT ok((SELECT count(*) FROM public.log WHERE id_business = 902 AND table_name = 'staff' AND id_staff = (SELECT id FROM public.staff WHERE id_business = 902 AND is_admin)) >= 1,
  'Q05 the POS login change writes a Log row');
SELECT atk.allowed(atk.owner_email(902), $$SELECT public.request_mode_switch('hybrid')$$, 'Q05 allowed: ask for hybrid');
SELECT is(pg_temp.owner_logs(902, 'business_sync', 'switch_requested_to'), 1::bigint, 'Q05 the mode-switch request writes a Log row');
SELECT ok((SELECT switch_requested_at IS NOT NULL FROM public.business_sync WHERE id_business = 902), 'Q05 the request time is recorded');
SELECT atk.allowed(atk.owner_email(902), 'SELECT public.go_back_to_cloud()', 'Q05 allowed: go back to cloud');
SELECT is(pg_temp.owner_logs(902, 'business_sync', 'switch_cancelled'), 1::bigint, 'Q05 going back to cloud writes a Log row');
SELECT atk.allowed(atk.owner_email(904), 'SELECT public.close_business()', 'Q05 allowed: close the hotel');
SELECT is(pg_temp.owner_logs(904, 'business', 'closed'), 1::bigint, 'Q05 closing the business writes a Log row');

SELECT is(atk.drift(), '', 'M03 no cache differs from its rows');

SELECT * FROM finish();
ROLLBACK;
