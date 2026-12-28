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

-- Q10 (0078): set_pending_order_status is the hybrid approval's step 2 only. In cloud mode the printer PC's login (or the
-- sync login) must not mark an app order approved that is on no bill. Example: Sara's 2 burgers show "approved", no ticket
-- prints, nobody is charged, and staff can no longer approve them.
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'on_site')$$,
  'Q10 setup: Sara orders from her table (901 is in cloud mode)');
SELECT max(id) AS q10_a FROM public.reservation_order_pending WHERE id_business = 901 \gset
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"approved","id_staff":5003}]')$$, :q10_a), 'SYNC_NOT_HYBRID',
  'Q10 the printer PC of a cloud-mode business marks an app order approved: refused, nothing saved');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"rejected","id_staff":5003,"reason":"x"}]')$$, :q10_a), 'SYNC_NOT_HYBRID',
  'Q10 the sync login of a cloud-mode business rejects an app order: refused, nothing saved');
-- the order is approved the cloud-mode way, then its status is put back to waiting by hand (guard off for this setup step
-- only): a hybrid local server that billed it while its step 2 never reached the cloud leaves exactly this behind
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_business = 901 AND id = :q10_a)), 'Q10 setup: staff approve it on the cloud');
ALTER TABLE public.reservation_order_pending DISABLE TRIGGER trg_reservation_order_pending_guard;
UPDATE public.reservation_order_pending SET status = 'pending', id_staff_approved = NULL, approved_at = NULL WHERE id_business = 901 AND id = :q10_a;
ALTER TABLE public.reservation_order_pending ENABLE TRIGGER trg_reservation_order_pending_guard;
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- the restaurant is hybrid now (a test setup step, as Q01 does)
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":2}]', 'on_site')$$,
  'Q10 setup: Sara orders again (hybrid)');
SELECT max(id) AS q10_b FROM public.reservation_order_pending WHERE id_business = 901 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":3}]', 'on_site')$$,
  'Q10 setup: and a third time');
SELECT max(id) AS q10_c FROM public.reservation_order_pending WHERE id_business = 901 \gset
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"rejected","id_staff":5003,"reason":"sold out"}]')$$, :q10_b),
  'Q10 allowed: the hybrid local server rejects an app order');
SELECT is((SELECT status::text FROM public.reservation_order_pending WHERE id_business = 901 AND id = :q10_b), 'rejected', 'Q10 the hybrid reject is saved');
-- Q10 (0443): while a mode switch is requested (switch_requested_to set), set_pending_order_status refuses 'approved'
-- with SYNC_LOCKDOWN and saves nothing (also in a mixed batch with a reject), while rejecting and expiring stay allowed;
-- another business's move (902) never blocks 901, and cancelling the move allows approving again
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'on_site')$$,
  'Q10 (0443) setup: fourth waiting order');
SELECT max(id) AS q10_d FROM public.reservation_order_pending WHERE id_business = 901 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'on_site')$$,
  'Q10 (0443) setup: fifth waiting order');
SELECT max(id) AS q10_e FROM public.reservation_order_pending WHERE id_business = 901 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'on_site')$$,
  'Q10 (0443) setup: sixth waiting order');
SELECT max(id) AS q10_f FROM public.reservation_order_pending WHERE id_business = 901 \gset
-- (A) 902 moving never blocks 901 from approving
UPDATE public.business_sync SET switch_requested_to = 'cloud' WHERE id_business = 902;
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"approved","id_staff":5003}]')$$, :q10_f),
  'Q10 (0443) (A) 902 moving does not block 901 from approving');
UPDATE public.business_sync SET switch_requested_to = NULL WHERE id_business = 902;
-- 901 requests move back to the cloud: approving is refused atomically, rejecting and expiring stay allowed
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.request_mode_switch('cloud')$$, 'Q10 (0443) setup: 901 asks to move back to cloud');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"approved","id_staff":5003}]')$$, :q10_c), 'SYNC_LOCKDOWN',
  'Q10 (0443) approving during a move back to cloud is refused with SYNC_LOCKDOWN');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"rejected","id_staff":5003,"reason":"no ice"},{"id":%s,"status":"approved","id_staff":5003}]')$$, :q10_d, :q10_c),
  'SYNC_LOCKDOWN', 'Q10 (0443) a mixed reject+approve batch during a move is refused atomically: neither row changes');
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"rejected","id_staff":5003,"reason":"sold out"}]')$$, :q10_d),
  'Q10 (0443) rejecting alone stays allowed during a move');
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"expired"}]')$$, :q10_e),
  'Q10 (0443) expiring a closed-bill order stays allowed during a move');
-- also refused while switching to hybrid (e.g. during download freeze before hybrid_started)
UPDATE public.business_sync SET switch_requested_to = 'hybrid' WHERE id_business = 901;
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"approved","id_staff":5003}]')$$, :q10_c), 'SYNC_LOCKDOWN',
  'Q10 (0443) approving while switch_requested_to = hybrid is also refused with SYNC_LOCKDOWN');
-- once the move is cancelled, approving works again
UPDATE public.business_sync SET switch_requested_to = 'cloud' WHERE id_business = 901;
SELECT atk.allowed(atk.owner(901), $$SELECT public.cancel_move_to_cloud()$$, 'Q10 (0443) setup: cancel the move');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'on_site')$$,
  'Q10 (0443) setup: seventh waiting order after cancel');
SELECT max(id) AS q10_g FROM public.reservation_order_pending WHERE id_business = 901 \gset
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format($$SELECT public.set_pending_order_status('[{"id":%s,"status":"approved","id_staff":5003}]')$$, :q10_g),
  'Q10 (0443) approving is allowed again after cancelling the move');
SELECT is((SELECT array_agg(status::text ORDER BY id) FROM public.reservation_order_pending
            WHERE id_business = 901 AND id IN (:q10_d, :q10_e, :q10_f, :q10_g)),
  ARRAY['rejected', 'expired', 'approved', 'approved'],
  'Q10 (0443) allowed transitions saved their expected statuses');
-- switching back to cloud finishes step 2 for the line already on a bill, from the line itself, and nothing else
UPDATE public.business_sync SET switch_requested_to = 'cloud' WHERE id_business = 901;
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('finish_to_cloud')$$,
  'Q10 allowed: the switch to cloud finishes');
SELECT ok((SELECT p.status = 'approved' AND p.id_staff_approved = ro.id_staff AND p.approved_at = ro.created_at
             FROM public.reservation_order_pending p JOIN public.reservation_order ro ON ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
            WHERE p.id_business = 901 AND p.id = :q10_a),
  'Q10 the order already on a bill is approved by the switch, with its line''s staff and time (it would otherwise expire on a bill)');
SELECT is((SELECT array_agg(status::text ORDER BY id) FROM public.reservation_order_pending WHERE id_business = 901 AND id IN (:q10_b, :q10_c)),
  ARRAY['rejected', 'pending'], 'Q10 the switch leaves a rejected order and an order on no bill as they were');
SELECT is((SELECT sync_type::text FROM public.business WHERE id = 901), 'cloud', 'Q10 the business is in cloud mode again');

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
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.request_local_server(%L)', atk.secret('new 901')), 'Q05 setup: a waiter asks from the new PC');
SELECT atk.allowed(atk.owner_email(901), format('SELECT public.approve_local_server(%L)', atk.pc('new 901')), 'Q05 allowed: pair a new server on a hybrid business');
SELECT ok((SELECT server_approved_at IS NOT NULL FROM public.business_sync WHERE id_business = 901), 'Q05 hybrid: the pairing time is recorded');
SELECT is(pg_temp.owner_logs(901, 'business_sync', 'id_local_server'), :logs_901::bigint, 'Q05 hybrid: no Log row on the read-only cloud copy');
-- 902 is in cloud mode: every owner action writes a Log row
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.request_local_server(%L)', atk.secret('new 902')), 'Q05 setup: a waiter asks from the PC');
SELECT atk.allowed(atk.owner_email(902), format('SELECT public.approve_local_server(%L)', atk.pc('new 902')), 'Q05 allowed: pair a server (cloud mode)');
SELECT is((SELECT details #>> '{id_local_server,new_value}' FROM public.log WHERE id_business = 902 AND table_name = 'business_sync' AND details ? 'id_local_server'),
  atk.pc('new 902')::text, 'Q05 pairing writes a Log row with the new server');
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

-- Q11 SERVER APPROVAL RULE (0094, 0095): any staff member asks from a new PC, it only waits, and only the owner approves
-- it (with a fresh email login) or rejects it. The shop is 903 (cloud mode); PC A and PC B are two new mini-PCs.
CREATE FUNCTION pg_temp.waiting(b bigint) RETURNS text LANGUAGE sql AS
  $f$ SELECT COALESCE(pending_local_server::text, '-') || '/' || COALESCE(pending_requested_by::text, '-') FROM public.business_sync WHERE id_business = b $f$;
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.request_local_server(%L)', atk.secret('A')), 'NO_PERMISSION', 'Q11 a customer asks for a PC');
SELECT atk.refused(atk.staff(903, 5004), format('SELECT public.request_local_server(%L)', atk.secret('A')), 'STAFF_INACTIVE', 'Q11 a suspended member asks');
SELECT atk.refused(atk.staff(903, 5002), 'SELECT public.request_local_server(NULL)', 'INVALID_VALUE', 'Q11 a request with no secret');
SELECT atk.allowed(atk.staff(903, 5002), format('SELECT public.request_local_server(%L)', atk.secret('A')), 'Q11 allowed: a member with no permission asks for PC A');
SELECT is(pg_temp.waiting(903), atk.pc('A') || '/5002', 'Q11 PC A waits, asked by member 5002');
SELECT is(pg_temp.waiting(902) LIKE atk.pc('A') || '%', false, 'Q11 another business is not touched');
SELECT is(atk.run(atk.server(903, 'sync', atk.pc('A')), 'SELECT public.get_sync_position()'), 'SERVER_REPLACED',
  'Q11 the waiting PC is refused by the cloud: it is not the server yet');
SELECT atk.refused(atk.staff(903, 5003), format('SELECT public.approve_local_server(%L)', atk.pc('A')), 'NO_PERMISSION', 'Q11 staff with every permission approve it');
SELECT atk.refused(atk.owner(903), format('SELECT public.approve_local_server(%L)', atk.pc('A')), 'EMAIL_LOGIN_NEEDED', 'Q11 the owner''s POS login approves it');
SELECT atk.refused(atk.owner_email(903), format('SELECT public.approve_local_server(%L)', gen_random_uuid()), 'SERVER_NOT_PENDING',
  'Q11 the owner approves a PC that is not waiting');
SELECT atk.allowed(atk.staff(903, 5001), format('SELECT public.request_local_server(%L)', atk.secret('B')), 'Q11 allowed: a newer request (PC B) replaces A');
SELECT atk.refused(atk.owner_email(903), format('SELECT public.approve_local_server(%L)', atk.pc('A')), 'SERVER_NOT_PENDING',
  'Q11 the owner approves PC A from an old screen after B replaced it');
SELECT atk.refused(atk.staff(903, 5003), 'SELECT public.reject_local_server()', 'NO_PERMISSION', 'Q11 staff reject the waiting PC');
SELECT atk.allowed(atk.owner(903), 'SELECT public.reject_local_server()', 'Q11 allowed: the owner rejects PC B (any owner login: it switches nothing off)');
SELECT is(pg_temp.waiting(903), '-/-', 'Q11 nothing waits after the rejection');
SELECT atk.refused(atk.owner(903), 'SELECT public.reject_local_server()', 'SERVER_NOT_PENDING', 'Q11 reject twice (two tablets)');
SELECT atk.allowed(atk.staff(903, 5001), format('SELECT public.request_local_server(%L)', atk.secret('B')), 'Q11 setup: PC B asks again');
SELECT atk.allowed(atk.owner_email(903, '0', 'otp'), format('SELECT public.approve_local_server(%L)', atk.pc('B')), 'Q11 allowed: the owner approves PC B');
SELECT is((SELECT id_local_server::text || '/' || pg_temp.waiting(903) FROM public.business_sync WHERE id_business = 903),
  atk.pc('B') || '/-/-', 'Q11 PC B is the server and the request is cleared');
SELECT isnt(atk.run(atk.server(903, 'sync', atk.pc('B')), 'SELECT public.get_sync_position()'), 'SERVER_REPLACED',
  'Q11 the approved PC is accepted by the cloud');
SELECT atk.refused(atk.staff(903, 5001), format('SELECT public.request_local_server(%L)', atk.secret('B')), 'INVALID_VALUE', 'Q11 asking for the PC that is already the server');
-- SHOP PC SECRET RULE: one PC serves one business. PC B also asks for 902, whose owner says yes to it
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.request_local_server(%L)', atk.secret('B')), 'Q11 setup: PC B asks for 902 too');
SELECT atk.refused(atk.owner_email(902), format('SELECT public.approve_local_server(%L)', atk.pc('B')), 'SERVER_ELSEWHERE',
  'Q11 the owner of 902 approves the PC that is 903''s server');
SELECT ok(pg_temp.owner_logs(903, 'business_sync', 'id_local_server') >= 1, 'Q11 the approval leaves a Log row (cloud mode)');

-- Q12 disconnect_local_server (0409): owner email login disconnects the active shop PC in cloud mode (no switch in progress)
SELECT atk.refused(atk.staff(903, 5003), 'SELECT public.disconnect_local_server()', 'NO_PERMISSION', 'Q12 staff with every permission disconnect the PC');
SELECT atk.refused(atk.owner(903), 'SELECT public.disconnect_local_server()', 'EMAIL_LOGIN_NEEDED', 'Q12 the owner''s POS login disconnects the PC');
SELECT atk.refused(atk.owner_email(901), 'SELECT public.disconnect_local_server()', 'INVALID_VALUE', 'Q12 hybrid business must move to cloud first');
-- cloud mode while a switch to hybrid is in progress: must use go_back_to_cloud, not disconnect_local_server
UPDATE public.business_sync SET switch_requested_to = 'hybrid' WHERE id_business = 903;
SELECT atk.refused(atk.owner_email(903), 'SELECT public.disconnect_local_server()', 'INVALID_VALUE', 'Q12 switch to hybrid in progress refuses disconnect');
UPDATE public.business_sync SET switch_requested_to = NULL WHERE id_business = 903;
SELECT atk.allowed(atk.owner_email(903), 'SELECT public.disconnect_local_server()', 'Q12 allowed: the owner disconnects PC B in cloud mode');
SELECT is((SELECT id_local_server FROM public.business_sync WHERE id_business = 903), NULL, 'Q12 id_local_server is cleared');
SELECT is((SELECT server_approved_at FROM public.business_sync WHERE id_business = 903), NULL, 'Q12 server_approved_at is cleared');
SELECT is(atk.run(atk.server(903, 'sync', atk.pc('B')), 'SELECT public.get_sync_position()'), 'SERVER_REPLACED',
  'Q12 the disconnected PC is immediately refused by the cloud');
SELECT is(pg_temp.owner_logs(903, 'business_sync', 'disconnected_local_server'), 1::bigint, 'Q12 disconnecting writes a Log row');
SELECT atk.refused(atk.owner_email(903), 'SELECT public.disconnect_local_server()', 'NOT_FOUND', 'Q12 disconnect twice (two tablets)');
SELECT atk.refused(atk.owner_email(902), 'SELECT public.disconnect_local_server()', 'NOT_FOUND', 'Q12 business with no PC connected');
-- another business (901) keeps its PC untouched
SELECT ok((SELECT id_local_server IS NOT NULL FROM public.business_sync WHERE id_business = 901), 'Q12 another business''s PC is untouched');

-- M02 (0127): the nightly job is run only by the database owner (cloud) or the shop PC's job runner: no login may start
-- it (a login running it every second would recount every business at once and flood the error log)
SELECT atk.refused(atk.anon(), 'CALL public.run_daily_jobs()', '42501', 'M02 anonymous runs the nightly job');
SELECT atk.refused(atk.staff(901, 5001), 'CALL public.run_daily_jobs()', '42501', 'M02 staff run the nightly job');
SELECT atk.refused(atk.owner(901), 'CALL public.run_daily_jobs()', '42501', 'M02 the owner runs the nightly job');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'CALL public.run_daily_jobs()', '42501',
  'M02 a local server login on the cloud runs the nightly job');
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_payments', 'fasolya_local_server']) r
            WHERE has_function_privilege(r, 'public.run_daily_jobs()', 'EXECUTE')), 0::bigint,
  'M02 guard (0445): no login or local-server role holds EXECUTE on the nightly job');
-- M02 (0445): no login may read or tamper with daily_job_run (e.g. setting last_day in the future to suppress recounts)
SELECT atk.refused(atk.owner(901), $$UPDATE public.daily_job_run SET last_day = DATE '2099-01-01' WHERE id_business = 901$$, '42501',
  'M02 (0445) owner cannot tamper with daily_job_run.last_day');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  $$UPDATE public.daily_job_run SET last_day = DATE '2099-01-01' WHERE id_business = 901$$, '42501',
  'M02 (0445) local server token cannot tamper with daily_job_run.last_day');
SELECT atk.refused(atk.anon(), 'SELECT * FROM public.daily_job_run', '42501',
  'M02 (0445) anonymous cannot read daily_job_run');

SELECT * FROM finish();
ROLLBACK;
