-- sql_test/70_sync.sql — the cloud only: Adam's business becomes hybrid; its cloud copy refuses staff writes; its active
-- local server's pushes are applied in order, a retry is skipped, an id collision is caught; a forged row of another
-- business stops the batch, a row for a table that never syncs is dropped and logged, an old server is refused.
-- SYNC POSITION RULE (0070-0072): on the cloud the position is saved with the rows and starts again for a new server; on
-- the local server the rows the restored cloud lost are sent again, and a restore older than the kept rows is refused.
-- SHOWN PRICE RULE (0074), local: an approval whose price changed since the customer ordered is refused.
SELECT current_setting('app.origin') = 'cloud' AS is_cloud \gset
\if :is_cloud
SELECT id AS adam_owner FROM public.staff WHERE id_business = 2 AND is_admin \gset
SELECT test.owner_email_login(2);
SET ROLE authenticated;
SELECT public.request_local_server('cccccccc-0000-0000-0000-000000000001');   -- SERVER APPROVAL RULE: asked from the PC
SELECT public.approve_local_server('cccccccc-0000-0000-0000-000000000001');
RESET ROLE;
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 2;    -- as SWITCH FROM CLOUD TO HYBRID step 2 does
SELECT test.login(2, :adam_owner);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), 1000, 'on_site')$$, 'HYBRID_READ_ONLY');
RESET ROLE;

-- Adam's local server pushes: a new table (place 5000) and a change-history row
SELECT set_config('request.jwt.claims', '{"login_kind": "sync", "id_business": 2, "id_local_server": "cccccccc-0000-0000-0000-000000000001", "sub": "cccccccc-0000-0000-0000-0000000000ff"}', false);
SET ROLE authenticated;
SELECT public.apply_sync_batch('[
  {"queue_id": 1, "table_name": "place", "op": "upsert", "payload": {"id": 5000, "id_business": 2, "number": 77, "status": "available", "is_deleted": false}},
  {"queue_id": 2, "table_name": "log", "op": "upsert", "payload": {"id": 5000, "id_business": 2, "table_name": "place", "record_id": 5000,
     "action": "insert", "details": {"number": 77}, "created_at": "2026-11-22T10:00:00+00:00"}}]');
-- the same batch again (the reply was lost): nothing changes, nothing fails
SELECT public.apply_sync_batch('[
  {"queue_id": 2, "table_name": "log", "op": "upsert", "payload": {"id": 5000, "id_business": 2, "table_name": "place", "record_id": 5000,
     "action": "insert", "details": {"number": 77}, "created_at": "2026-11-22T13:00:00+03:00"}}]');
SELECT test.expect_error($$SELECT public.apply_sync_batch('[{"queue_id": 3, "table_name": "log", "op": "upsert", "payload": {"id": 5000, "id_business": 2,
  "table_name": "place", "record_id": 5000, "action": "insert", "details": {"number": 99}, "created_at": "2026-11-22T10:00:00+00:00"}}]')$$, 'SYNC_ROW_FAILED');
SELECT test.expect_error($$SELECT public.apply_sync_batch('[{"queue_id": 4, "table_name": "place", "op": "upsert", "payload": {"id": 5001, "id_business": 1,
  "number": 1, "status": "available", "is_deleted": false}}]')$$, 'SYNC_WRONG_BUSINESS');
SELECT test.eq((public.apply_sync_batch('[{"queue_id": 5, "table_name": "business", "op": "upsert", "payload": {"id": 2, "id_business": 2,
  "closed_at": "2026-11-22T00:00:00+00:00"}}]') -> 'dropped' -> 0 ->> 'table_name'), 'business', 'a row for a table that never syncs is dropped');
RESET ROLE;
SELECT test.eq((SELECT number FROM public.place WHERE id_business = 2 AND id = 5000), 77, 'the pushed table is on the cloud');
SELECT test.eq((SELECT count(*) FROM public.log WHERE id_business = 2 AND id = 5000), 1::bigint, 'the retried history row is there once');
SELECT test.eq((SELECT closed_at IS NULL FROM public.business WHERE id = 2), true, 'a forged "close the business" row did nothing');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 2 AND error_code = 'SYNC_TABLE_REFUSED'), 1::bigint, 'the forged row is logged');
-- SYNC POSITION RULE (0071): the cloud saved how far it got with the rows (5: the collision batch and the forged one rolled back)
SET ROLE authenticated;
SELECT test.eq((public.get_sync_position() ->> 'last_applied_queue_id')::bigint, 5::bigint, 'the cloud says it applied up to queue row 5');
RESET ROLE;
UPDATE public.business_sync SET last_applied_queue_id = 2 WHERE id_business = 2;   -- the cloud restored to an earlier time
SET ROLE authenticated;
SELECT test.eq((public.get_sync_position() ->> 'last_applied_queue_id')::bigint, 2::bigint, 'after a restore it says row 2, with its data');
RESET ROLE;
-- a server the owner replaced is refused
SELECT set_config('request.jwt.claims', '{"login_kind": "sync", "id_business": 2, "id_local_server": "dddddddd-0000-0000-0000-000000000009", "sub": "cccccccc-0000-0000-0000-0000000000ff"}', false);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.apply_sync_batch('[]')$$, 'SERVER_REPLACED');
RESET ROLE;
SELECT test.eq(public.fn_sync_checksum('place', 2, ARRAY['id', 'number', 'status']) = public.fn_sync_checksum('place', 2, ARRAY['status', 'number', 'id']), true,
  'checksum does not depend on the order the columns are listed');
\else
-- SYNC POSITION RULE (0072), the local side: Adam's PC sent rows 9000001-9000005; the restored cloud says it has up to 9000003
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, op, payload, status, completed_at)
SELECT 9000000 + n, 2, 'place', 1000, 'upsert', '{}'::jsonb, 'completed', now() FROM generate_series(1, 5) n;
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, op, payload, status, completed_at)
VALUES (9000010, 1, 'place', 1000, 'upsert', '{}'::jsonb, 'completed', now());
SELECT test.eq(public.requeue_after_cloud_restore(2, 9000003), 2, 'the two rows the cloud lost are sent again');
SELECT test.eq((SELECT string_agg(id || ':' || status, ' ' ORDER BY id) FROM public.sync_queue WHERE id BETWEEN 9000001 AND 9000010),
  '9000001:completed 9000002:completed 9000003:completed 9000004:pending 9000005:pending 9000010:completed',
  'only rows after the cloud''s position, and only this business''s, go back to pending');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 2 AND error_code = 'SYNC_RESENT'), 1::bigint,
  'sending rows again is logged');
SELECT test.eq(public.requeue_after_cloud_restore(2, 9000005), 0, 'a cloud that is not behind changes nothing');
SELECT test.expect_error($$SELECT public.requeue_after_cloud_restore(2, NULL)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.requeue_after_cloud_restore(2, -1)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.requeue_after_cloud_restore(99, 0)$$, 'NOT_FOUND');
-- the cleanup keeps the highest id it deleted, per business
UPDATE public.sync_queue SET status = 'completed', completed_at = now() - interval '31 days' WHERE id IN (9000001, 9000002, 9000010);
SELECT test.eq(public.cleanup_sync_queue() >= 3, true, 'the cleanup deletes completed rows older than 30 days');
SELECT test.eq((SELECT last_cleaned_queue_id FROM public.business_sync WHERE id_business = 2), 9000002::bigint, 'Adam''s highest deleted row is kept');
SELECT test.eq((SELECT last_cleaned_queue_id FROM public.business_sync WHERE id_business = 1), 9000010::bigint, 'Riva''s is kept apart');
-- the cloud restored further back than the rows kept here: refused, nothing changes
SELECT test.expect_error($$SELECT public.requeue_after_cloud_restore(2, 9000001)$$, 'SYNC_RESTORE_TOO_OLD');
SELECT test.eq((SELECT status FROM public.sync_queue WHERE id = 9000003), 'completed'::public.sync_status, 'nothing was sent over the hole');
SELECT test.eq(public.requeue_after_cloud_restore(2, 9000002), 1, 'right at the deleted rows is fine: the row after it is still here and is sent again');
-- no login can call it: only the local server's own program
SELECT test.login(2, 1000);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.requeue_after_cloud_restore(2, 0)$$, '42501');
RESET ROLE;
-- SHOWN PRICE RULE (0074), hybrid: the local server approves against the local price with the price the customer saw
SELECT id AS adam_owner_local FROM public.staff WHERE id_business = 2 AND is_admin \gset
SELECT test.expect_error($$SELECT public.approve_online_order(2, $$ || :adam_owner_local || $$, '[{"id_pending": 9100001, "id_product": 1001, "quantity": 1}]',
  'takeaway', 'cccccccc-0000-0000-0000-000000000077', NULL, NULL, NULL, NULL)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.approve_online_order(2, $$ || :adam_owner_local || $$, '[{"id_pending": 9100001, "id_product": 1001, "quantity": 1, "price_shown": 14000}]',
  'takeaway', 'cccccccc-0000-0000-0000-000000000077', NULL, NULL, NULL, NULL)$$, 'PRICE_CHANGED');
SELECT test.eq((SELECT count(*) FROM public.reservation_order WHERE id_business = 2 AND id_reservation_order_pending = 9100001), 0::bigint,
  'a refused approval saves no line');
SELECT test.eq((public.approve_online_order(2, :adam_owner_local, '[{"id_pending": 9100001, "id_product": 1001, "quantity": 1, "price_shown": 15000}]',
  'takeaway', 'cccccccc-0000-0000-0000-000000000077', NULL, NULL, NULL, NULL) -> 'approved' -> 0)::bigint, 9100001::bigint,
  'the price the customer saw is still the price: approved');
\endif

-- LIVE UPDATES WAKE-UP (0156), local: the NOTIFY names the business, the table and the change, never the row, because
-- any session may LISTEN to any channel (the payload itself is checked by shop-pc/server/src/server.int.test.ts)
SELECT current_setting('app.origin') = 'local' AS is_local \gset
\if :is_local
SELECT test.eq((SELECT prosrc ~ 'pg_notify\(''sync_queue'', pg_catalog\.jsonb_build_object\(''id_business'', \(v_row ->> ''id_business''\)::bigint,\s*''table'', TG_TABLE_NAME, ''op'', TG_OP\)::text\)'
                   AND (SELECT count(*) FROM regexp_matches(prosrc, 'pg_notify', 'g')) = 1
                  FROM pg_proc WHERE oid = 'public.fn_sync_enqueue()'::regprocedure), true,
  'the sync wake-up names only the business, the table and the change, never the row');
\endif

-- HYBRID ONLINE ORDERS (0158), local: the shop PC learns which app orders are already on one of its bills
-- (Approval order: APPROVAL CHECK, On reject). Adam's takeaway above put waiting order 9100001 on a new open bill.
\if :is_local
SELECT test.eq((public.list_app_order_lines(2, NULL) -> 0 ->> 'id_pending')::bigint, 9100001::bigint, 'the open bill''s app line is listed');
SELECT test.eq((public.list_app_order_lines(2, NULL) -> 0 ->> 'is_open')::boolean, true, 'on an open bill');
SELECT test.eq((public.list_app_order_lines(2, ARRAY[9100001]::bigint[]) -> 0 ->> 'id_staff')::bigint, :adam_owner_local::bigint,
  'by its pending id, with the staff member who approved it');
SELECT test.eq(public.list_app_order_lines(1, NULL), '[]'::jsonb, 'Riva sees none of Adam''s lines (BUSINESS ISOLATION RULE)');
SELECT test.eq(public.list_app_order_lines(1, ARRAY[9100001]::bigint[]), '[]'::jsonb, 'not even by its id');
-- a cancelled line is on no bill any more
UPDATE public.reservation_order SET is_deleted = true, deleted_at = now() WHERE id_business = 2 AND id_reservation_order_pending = 9100001;
SELECT test.eq(public.list_app_order_lines(2, ARRAY[9100001]::bigint[]), '[]'::jsonb, 'a cancelled line is left out');
-- only the shop PC program's own role may call it: it takes the business as an input
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r
                 WHERE has_function_privilege(r, 'public.list_app_order_lines(bigint,bigint[])', 'EXECUTE')), 0::bigint, 'no login may call it');
SELECT test.eq(has_function_privilege('fasolya_local_server', 'public.list_app_order_lines(bigint,bigint[])', 'EXECUTE'), true,
  'the shop PC program may');
\endif

-- SYNC WORKER (0161), local: the worker's batch in queue order, the RETRY RULE, and switching itself off
\if :is_local
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, payload) VALUES
  (9200001, 1, 'place', 1, '{"id": 1}'), (9200002, 1, 'place', 2, '{"id": 2}'), (9200003, 1, 'place', 3, '{"id": 3}'),
  (9200004, 2, 'place', 4, '{"id": 4}');
SELECT test.eq((SELECT jsonb_agg(x -> 'queue_id') FROM jsonb_array_elements(public.next_sync_batch(1, 2)) x), '[9200001, 9200002]'::jsonb,
  'the oldest rows first, as many as asked, and only Riva''s');
SELECT test.eq((SELECT count(*) FROM public.sync_queue WHERE id IN (9200001, 9200002) AND status = 'in_progress'), 2::bigint, 'they are being sent');
-- the cloud refused the second one: it waits 10 seconds, the first goes back to waiting as it was
SELECT test.eq(public.fail_sync_row(1, 9200002, 'SYNC_ROW_FAILED') > now() + interval '9 seconds', true, 'the failed row waits 10 seconds');
SELECT test.eq((SELECT attempts || ' ' || status FROM public.sync_queue WHERE id = 9200002), '1 pending', 'counted, still waiting: no failed state');
SELECT test.eq((SELECT attempts || ' ' || status FROM public.sync_queue WHERE id = 9200001), '0 pending', 'the row before it is untouched');
-- the rows before it go out on their own; then the queue waits behind the failed row (ORDER: never skip ahead)
SELECT test.eq((SELECT jsonb_agg(x -> 'queue_id') FROM jsonb_array_elements(public.next_sync_batch(1, 1)) x), '[9200001]'::jsonb, 'the row before it alone');
SELECT test.eq(public.finish_sync_rows(1, ARRAY[9200001, 9200004]::bigint[]), 1, 'saved by the cloud; Adam''s row is not Riva''s to finish');
SELECT test.eq(public.next_sync_batch(1, 200), '[]'::jsonb, 'the failed row is now the oldest and waits: nothing skips ahead');
SELECT test.eq((SELECT status FROM public.sync_queue WHERE id = 9200003), 'pending'::public.sync_status, 'the row after it waits behind it');
-- the backoff grows: 10 s, 30 s, 1 min, 2 min, then 5 min forever
UPDATE public.sync_queue SET attempts = 7 WHERE id = 9200002;
SELECT test.eq(public.fail_sync_row(1, 9200002, 'x') BETWEEN now() + interval '299 seconds' AND now() + interval '301 seconds', true, 'then every 5 minutes');
SELECT test.expect_error($$SELECT public.fail_sync_row(1, 9200004, 'x')$$, 'NOT_FOUND');
SELECT test.expect_error($$SELECT public.next_sync_batch(1, 201)$$, 'INVALID_VALUE');
-- a row left in progress by a stopped worker is sent again by the next one
UPDATE public.sync_queue SET next_attempt_at = now() - interval '1 second' WHERE id = 9200002;
UPDATE public.sync_queue SET status = 'in_progress' WHERE id = 9200003;
SELECT test.eq((SELECT jsonb_agg(x -> 'queue_id') FROM jsonb_array_elements(public.next_sync_batch(1, 200)) x), '[9200002, 9200003]'::jsonb,
  'a stopped worker''s rows are sent again, in order');
-- switched off: no write is taken any more (ONE ACTIVE SERVER RULE point 3)
SELECT public.mark_server_replaced(1);
SELECT test.eq((SELECT is_replaced FROM public.business_sync WHERE id_business = 1), true, 'the PC switched itself off');
SELECT test.login(1, 1000);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'SERVER_REPLACED');
RESET ROLE;
UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1;
-- no login may call them: only the shop PC program's own role
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r,
                 unnest(ARRAY['public.next_sync_batch(bigint,integer)', 'public.finish_sync_rows(bigint,bigint[])',
                              'public.fail_sync_row(bigint,bigint,text)', 'public.mark_server_replaced(bigint)',
                              'public.count_unsent_sync_rows(bigint)', 'public.check_stale_sync_queue(bigint)',
                              'public.next_system_errors(bigint,integer)', 'public.mark_system_errors_synced(bigint,bigint[])']) f
                 WHERE has_function_privilege(r, f, 'EXECUTE')), 0::bigint, 'no login may run the sync worker''s functions');
-- the changes waiting, for the owner's card (0165): this business's unfinished rows, never another's
SELECT test.eq(public.count_unsent_sync_rows(1), (SELECT count(*)::integer FROM public.sync_queue WHERE id_business = 1 AND status <> 'completed'),
  'count_unsent_sync_rows: every row of the business not yet completed');
SELECT test.eq(public.count_unsent_sync_rows(-1), 0, 'and nothing of a business that is not here');
DELETE FROM public.sync_queue WHERE id BETWEEN 9200001 AND 9200004;

-- STALE QUEUE ALERT (0166, SYNC HEALTH RULE): the oldest unsent change waiting 30 minutes writes one warning, at 1 hour
-- one critical row, never more; a fresh change or one sent again after a cloud restore raises nothing
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, payload, created_at, updated_at) VALUES
  (9300001, 1, 'place', 1, '{"id": 1}', now() - interval '10 minutes', now() - interval '10 minutes');
SELECT test.eq(public.check_stale_sync_queue(1), NULL::jsonb, 'a change waiting 10 minutes is not stuck');
UPDATE public.sync_queue SET created_at = now() - interval '40 minutes', updated_at = now() - interval '1 minute', attempts = 3,
       last_error = 'SYNC_ROW_FAILED: refused' WHERE id = 9300001;
SELECT test.eq(public.check_stale_sync_queue(1) ->> 'logged', 'true', 'refused for 40 minutes: a warning is written');
SELECT test.eq(public.check_stale_sync_queue(1) ->> 'logged', 'false', 'only once');
SELECT test.eq((SELECT jsonb_build_object('severity', severity, 'source', error_source, 'record', record_id, 'attempts', error_details -> 'attempts',
                  'last_error', error_details ->> 'last_error')
                  FROM public.system_error_log WHERE error_code = 'SYNC_STUCK_ROWS' AND record_id = 9300001),
  jsonb_build_object('severity', 'warning', 'source', 'sync', 'record', 9300001, 'attempts', 3, 'last_error', 'SYNC_ROW_FAILED: refused'),
  'the row says which change, how many tries and the cloud''s last error');
UPDATE public.sync_queue SET created_at = now() - interval '70 minutes' WHERE id = 9300001;
SELECT test.eq(public.check_stale_sync_queue(1) ->> 'severity', 'critical', 'an hour: critical');
SELECT test.eq(public.check_stale_sync_queue(1) ->> 'logged', 'false', 'critical once too');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE error_code = 'SYNC_STUCK_ROWS' AND record_id = 9300001), 2::bigint,
  'two rows for a change stuck an hour, not one every 30 seconds');
-- sent again after a cloud restore (attempts 0, requeue_after_cloud_restore): counted from that moment
UPDATE public.sync_queue SET attempts = 0, last_error = NULL, created_at = now() - interval '3 days', updated_at = now() - interval '2 minutes'
 WHERE id = 9300001;
SELECT test.eq(public.check_stale_sync_queue(1), NULL::jsonb, 'a change sent again after a restore raises no false alarm');
SELECT test.eq(public.check_stale_sync_queue(2), NULL::jsonb, 'another business''s queue is its own');
DELETE FROM public.sync_queue WHERE id = 9300001;

-- THE LOG WORKER (0166, SYSTEM ERROR LOG SYNC RULE): this PC's unsent error rows of the business, oldest first; marked once
-- the cloud has them
SELECT test.eq((SELECT bool_and((x ->> 'counter')::bigint > 0) AND count(*) = (SELECT count(*) FROM public.system_error_log
                  WHERE id_business = 1 AND origin = 'local' AND NOT is_synced LIMIT 200)
                  FROM jsonb_array_elements(public.next_system_errors(1, 200)) x), true, 'every unsent row of the business');
SELECT test.eq((SELECT jsonb_agg((x ->> 'counter')::bigint) = (SELECT jsonb_agg(c ORDER BY c) FROM (SELECT (y ->> 'counter')::bigint c
                  FROM jsonb_array_elements(public.next_system_errors(1, 200)) y) z)
                  FROM jsonb_array_elements(public.next_system_errors(1, 200)) x), true, 'in counter order');
SELECT test.eq(jsonb_array_length(public.next_system_errors(1, 1)), 1, 'no more than asked');
SELECT test.expect_error($$SELECT public.next_system_errors(1, 201)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.next_system_errors(1, 0)$$, 'INVALID_VALUE');
SELECT test.eq(public.mark_system_errors_synced(1, ARRAY(SELECT (x ->> 'id')::bigint FROM jsonb_array_elements(public.next_system_errors(1, 200)) x)) > 0,
  true, 'the rows the cloud accepted are marked sent');
SELECT test.eq(public.next_system_errors(1, 200), '[]'::jsonb, 'and are not sent again');
SELECT test.eq(public.mark_system_errors_synced(2, ARRAY(SELECT id FROM public.system_error_log WHERE id_business = 1)), 0,
  'another business''s ids mark nothing');
\endif
