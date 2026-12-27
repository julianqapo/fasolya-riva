-- sql_test/70_sync.sql — the cloud only: Adam's business becomes hybrid; its cloud copy refuses staff writes; its active
-- local server's pushes are applied in order, a retry is skipped, an id collision is caught; a forged row of another
-- business stops the batch, a row for a table that never syncs is dropped and logged, an old server is refused.
-- SYNC POSITION RULE (0070-0072): on the cloud the position is saved with the rows and starts again for a new server; on
-- the local server the rows the restored cloud lost are sent again, and a restore older than the kept rows is refused.
-- SHOWN PRICE RULE (0074), local: an approval whose price changed since the customer ordered is refused.
-- the checks that "no login may call" a function ask anon too: a shop PC's database never makes it (0001), so it is made
-- here when missing, as 80_anonymous.sql does; without it a fresh machine's local run stops on "role anon does not exist"
-- (TESTS RUN ON ANY MACHINE)
DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF; END $$;
SELECT current_setting('app.origin') = 'cloud' AS is_cloud \gset
\if :is_cloud
SELECT id AS adam_owner FROM public.staff WHERE id_business = 2 AND is_admin \gset
SELECT test.owner_email_login(2);
SET ROLE authenticated;
SELECT public.request_local_server('adams-shop-pc-secret-in-the-tests-000000001');   -- SERVER APPROVAL RULE: asked from the PC, with its secret
SELECT public.approve_local_server('4a5fc7a7-c363-e50c-764f-bce8bb17dfac');   -- the id the cloud makes from it (SHOP PC SECRET RULE)
RESET ROLE;
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 2;    -- as SWITCH FROM CLOUD TO HYBRID step 2 does
SELECT test.login(2, :adam_owner);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), 1000, 'on_site')$$, 'HYBRID_READ_ONLY');
RESET ROLE;

-- Adam's local server pushes: a new table (place 5000) and a change-history row
SELECT set_config('request.jwt.claims', '{"login_kind": "sync", "id_business": 2, "id_local_server": "4a5fc7a7-c363-e50c-764f-bce8bb17dfac", "sub": "cccccccc-0000-0000-0000-0000000000ff"}', false);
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

-- THE TRIMMING OF NUMBERS (0170), both servers: the same number written 24.000 on one server and 24 on the other (a JSON
-- value that crossed through a program) is written the same way (the comparison itself counts rows since 0240)
SELECT test.eq(public.fn_jsonb_trim_scale('{"a": [1.50, {"b": 24.000, "c": "24.000"}], "d": 7, "e": null}')::text,
  '{"a": [1.5, {"b": 24, "c": "24.000"}], "d": 7, "e": null}', 'numbers lose their trailing zeros, inside objects and arrays; text stays');
SELECT test.eq(public.fn_jsonb_trim_scale(NULL), NULL::jsonb, 'nothing stays nothing');
-- a scratch table shaped like a synced one (a JSON column, like log.details), dropped at once
CREATE TABLE public.trim_test (id integer PRIMARY KEY, id_business bigint NOT NULL, details jsonb);
INSERT INTO public.trim_test VALUES (1, 1, '{"quantity": {"old_value": 24.000}}'), (2, 2, '{"quantity": {"old_value": 24}}'),
                                    (3, 3, '{"quantity": {"old_value": 24.5}}');
-- WHAT THE TWO SERVERS COMPARE (0240, owner 2026-12-06): the business's number of rows, never its values
SELECT test.eq(public.fn_sync_checksum('trim_test', 1, ARRAY['details']), '1', 'one row of this business: 1, never another business''s rows');
SELECT test.eq(public.fn_sync_checksum('trim_test', 1, ARRAY['details']), public.fn_sync_checksum('trim_test', 3, ARRAY['details']),
  'a different value, the same number of rows: the same answer (the owner''s choice: only a missing row is looked for)');
INSERT INTO public.trim_test VALUES (4, 1, '{}');
SELECT test.eq(public.fn_sync_checksum('trim_test', 1, ARRAY['details']), '2', 'a row more on one side: a different answer');
DROP TABLE public.trim_test;
SELECT test.eq(has_function_privilege('fasolya_local_server', 'public.fn_jsonb_trim_scale(jsonb)', 'EXECUTE')
  OR has_function_privilege('authenticated', 'public.fn_jsonb_trim_scale(jsonb)', 'EXECUTE'), false, 'the trimming is internal');

-- LIVE UPDATES WAKE-UP (0156), local: the NOTIFY names the business, the table and the change, never the row, because
-- any session may LISTEN to any channel (the payload itself is checked by shop-pc/server/src/tests/server.int.test.ts)
SELECT current_setting('app.origin') = 'local' AS is_local \gset
\if :is_local
SELECT test.eq((SELECT prosrc ~ 'pg_notify\(''sync_queue'', pg_catalog\.jsonb_build_object\(''id_business'', \(v_row ->> ''id_business''\)::bigint,\s*''table'', TG_TABLE_NAME, ''op'', TG_OP\)::text\)'
                   AND (SELECT count(*) FROM regexp_matches(prosrc, 'pg_notify', 'g')) = 1
                  FROM pg_proc WHERE oid = 'public.fn_sync_enqueue()'::regprocedure), true,
  'the sync wake-up names only the business, the table and the change, never the row');
\endif

-- SYNC QUEUE GUARD (sql/RULES.md; owner, 2026-12-06): every table of this database is checked against WHERE EACH TABLE EXISTS
-- (sql/INDEX.md, handed in by run.sh as :table_groups). A table in group 1 (both, synced) has the sync queue trigger on the
-- shop PC and the read-only guard on both servers; a table in no group, or with the queue trigger outside group 1, fails.
-- Why: a new table that forgot its queue trigger keeps its rows on the shop PC only; the queue looks empty, and since
-- 2026-12-19 nothing counts the tables against the cloud, so this test and the commit check are what notice it. Example:
-- printer (0208) without the trigger, and a new shop PC would know no printer.
-- queued_fully (owner, 2026-12-19): the trigger is there AND copies every change: on, after each row's insert, update and
-- delete, on every column, with no condition, calling fn_sync_enqueue. Why: a trigger with the right name that skips some
-- changes passed by its name. Example: one made AFTER INSERT only; every price change stayed on the shop PC.
-- a view, not a table: read again each time, so the checks below that break a trigger on purpose see it
CREATE TEMP VIEW guard_tables AS
  SELECT c.oid, c.relname, :'table_groups'::jsonb -> c.relname AS groups,
         EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'a_sync_enqueue') AS queued,
         EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid
                  WHERE t.tgrelid = c.oid AND t.tgname = 'a_sync_enqueue' AND p.proname = 'fn_sync_enqueue'
                    AND p.pronamespace = 'public'::regnamespace AND t.tgenabled = 'O' AND t.tgqual IS NULL
                    AND (t.tgtype & 95) = 29 AND pg_catalog.cardinality(t.tgattr::int2[]) = 0) AS queued_fully,
         EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_mirror_guard') AS mirrored
    FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p');
SELECT test.eq((SELECT string_agg(relname, ', ' ORDER BY relname) FROM guard_tables
                 WHERE groups IS NULL OR jsonb_typeof(groups) <> 'array' OR jsonb_array_length(groups) <> 1), NULL::text,
  'GUARD: every table of this database is in exactly one group of WHERE EACH TABLE EXISTS');
SELECT test.eq((SELECT string_agg(relname, ', ' ORDER BY relname) FROM guard_tables
                 WHERE groups = '["1"]' AND NOT mirrored), NULL::text, 'GUARD: every synced table has its read-only guard');
SELECT test.eq((SELECT string_agg(relname, ', ' ORDER BY relname) FROM guard_tables
                 WHERE groups <> '["1"]' AND (queued OR mirrored)), NULL::text, 'GUARD: no table outside group 1 is queued or guarded as synced');
SELECT test.eq((SELECT string_agg(relname, ', ' ORDER BY relname) FROM guard_tables
                 WHERE groups = CASE WHEN :'is_local'::boolean THEN '["3"]'::jsonb ELSE '["4"]'::jsonb END), NULL::text,
  'GUARD: no table of the other server only is created here');
\if :is_local
SELECT test.eq((SELECT string_agg(relname, ', ' ORDER BY relname) FROM guard_tables WHERE groups = '["1"]' AND NOT queued), NULL::text,
  'GUARD: every synced table has its sync queue trigger on the shop PC');
SELECT test.eq((SELECT string_agg(relname, ', ' ORDER BY relname) FROM guard_tables WHERE groups = '["1"]' AND NOT queued_fully), NULL::text,
  'GUARD: each sync queue trigger copies every change: on, after every insert, update and delete of each row, no condition');
-- the guard catches a trigger that skips changes: printer's made AFTER INSERT only, then turned off; each is undone
BEGIN;
DROP TRIGGER a_sync_enqueue ON public.printer;
CREATE TRIGGER a_sync_enqueue AFTER INSERT ON public.printer FOR EACH ROW EXECUTE FUNCTION public.fn_sync_enqueue();
SELECT test.eq((SELECT queued AND NOT queued_fully FROM guard_tables WHERE relname = 'printer'), true,
  'GUARD: a queue trigger on insert only does not pass');
ROLLBACK;
BEGIN;
ALTER TABLE public.printer DISABLE TRIGGER a_sync_enqueue;
SELECT test.eq((SELECT queued AND NOT queued_fully FROM guard_tables WHERE relname = 'printer'), true,
  'GUARD: a queue trigger that was turned off does not pass');
ROLLBACK;
SELECT test.eq((SELECT queued_fully FROM guard_tables WHERE relname = 'printer'), true, 'GUARD: and the real one is back');
\else
SELECT test.eq((SELECT string_agg(relname, ', ' ORDER BY relname) FROM guard_tables WHERE queued), NULL::text,
  'GUARD: the cloud queues nothing');
\endif
DROP VIEW guard_tables;

-- HYBRID ONLINE ORDERS (0158), local: the shop PC learns which app orders are already on one of its bills
-- (Approval order: APPROVAL CHECK). remove_app_line_after_cancel and list_removed_app_order_lines below are not called since
-- 2026-12-07 (the cloud approves before the bill); they stay, and so do their tests, while the functions exist. Adam's takeaway above put waiting order 9100001 on a new open bill.
\if :is_local
SELECT test.eq((public.list_app_order_lines(2, NULL) -> 0 ->> 'id_pending')::bigint, 9100001::bigint, 'the open bill''s app line is listed');
SELECT test.eq((public.list_app_order_lines(2, NULL) -> 0 ->> 'is_open')::boolean, true, 'on an open bill');
SELECT test.eq((public.list_app_order_lines(2, ARRAY[9100001]::bigint[]) -> 0 ->> 'id_staff')::bigint, :adam_owner_local::bigint,
  'by its pending id, with the staff member who approved it');
SELECT test.eq(public.list_app_order_lines(1, NULL), '[]'::jsonb, 'Riva sees none of Adam''s lines (BUSINESS ISOLATION RULE)');
SELECT test.eq(public.list_app_order_lines(1, ARRAY[9100001]::bigint[]), '[]'::jsonb, 'not even by its id');
-- the customer cancelled after the line was on the bill: the shop PC takes it off (0207)
SELECT (public.list_app_order_lines(2, ARRAY[9100001]::bigint[]) -> 0 ->> 'id_line')::bigint AS app_line \gset
SELECT test.eq(public.remove_app_line_after_cancel(1, :app_line) ->> 'removed', 'false', 'another business removes nothing');
SELECT test.eq(public.remove_app_line_after_cancel(2, :app_line) ->> 'removed', 'true', 'the shop PC takes the cancelled line off');
SELECT test.eq((SELECT is_deleted AND NOT is_wasted FROM public.reservation_order WHERE id_business = 2 AND id = :app_line), true,
  'off the bill, and nothing was cooked so the stock goes back');
SELECT test.eq((SELECT jsonb_agg(x ->> 'is_deleted') FROM jsonb_array_elements(public.list_app_order_lines(2, ARRAY[9100001]::bigint[])) x),
  '["true"]'::jsonb, 'a cancelled line is listed, marked cancelled: the dish was placed (0266)');
SELECT test.eq(public.list_app_order_lines(2, NULL), '[]'::jsonb, 'without ids, only the lines on open bills, never a cancelled one');
SELECT test.eq((public.list_removed_app_order_lines(2) -> 0 ->> 'id_pending')::bigint, 9100001::bigint, 'the page still shows it');
SELECT test.eq(public.list_removed_app_order_lines(1), '[]'::jsonb, 'Riva sees none of Adam''s removed lines');
SELECT test.eq(public.remove_app_line_after_cancel(2, :app_line) ->> 'removed', 'false', 'already off: nothing more is written');
SELECT test.eq((SELECT status = 'cancelled' FROM public.customer_order_tracking WHERE id_business = 2 AND id_reservation =
  (SELECT id_reservation FROM public.reservation_order WHERE id_business = 2 AND id = :app_line)), true,
  'the phone stops saying the takeaway is being prepared');
-- ONE LINE PER APP DISH (0265; replaced 0218): approving it again (the APPROVAL CHECK, a retry)
-- adds nothing: its line was made, and staff took it off. Before 0265 it went on a new bill and was cooked again.
SELECT test.eq((public.approve_online_order(2, :adam_owner_local, '[{"id_pending": 9100001, "id_product": 1001, "quantity": 1, "price_shown": 15000}]',
  'takeaway', 'cccccccc-0000-0000-0000-000000000077', NULL, NULL, NULL, NULL) ->> 'id_reservation')::bigint,
  (SELECT id_reservation FROM public.reservation_order WHERE id_business = 2 AND id = :app_line), 'approved again: the bill of its cancelled line');
SELECT test.eq((SELECT count(*) || ' lines, ' || count(*) FILTER (WHERE is_deleted) || ' cancelled' FROM public.reservation_order
                 WHERE id_business = 2 AND id_reservation_order_pending = 9100001), '1 lines, 1 cancelled', 'and no new line');
SELECT test.eq((SELECT status::text FROM public.customer_order_tracking WHERE id_business = 2 AND id_reservation =
  (SELECT id_reservation FROM public.reservation_order WHERE id_business = 2 AND id = :app_line)), 'cancelled', 'the phone still says cancelled');
-- only the shop PC program's own role may call them: they take the business as an input
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r
                 WHERE has_function_privilege(r, 'public.list_app_order_lines(bigint,bigint[])', 'EXECUTE')
                    OR has_function_privilege(r, 'public.remove_app_line_after_cancel(bigint,bigint)', 'EXECUTE')
                    OR has_function_privilege(r, 'public.list_removed_app_order_lines(bigint)', 'EXECUTE')), 0::bigint, 'no login may call them');
SELECT test.eq(has_function_privilege('fasolya_local_server', 'public.list_app_order_lines(bigint,bigint[])', 'EXECUTE')
           AND has_function_privilege('fasolya_local_server', 'public.remove_app_line_after_cancel(bigint,bigint)', 'EXECUTE')
           AND has_function_privilege('fasolya_local_server', 'public.list_removed_app_order_lines(bigint)', 'EXECUTE'), true,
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
-- backward clock correction (0406): rows saved while the PC's clock was ahead are clamped back to now() instead of freezing sync
UPDATE public.sync_queue SET status = 'pending', attempts = 0, created_at = now() + interval '1 day', updated_at = now() + interval '1 day',
       next_attempt_at = now() + interval '1 day' WHERE id = 9200002;
SELECT test.eq(public.check_stale_sync_queue(1), NULL::jsonb, 'a future row does not raise an immediate alert');
SELECT test.eq((SELECT created_at <= now() AND updated_at <= now() FROM public.sync_queue WHERE id = 9200002), true,
  'check_stale_sync_queue pulls future timestamps back to now() so offline alerts still count');
UPDATE public.sync_queue SET attempts = 0, created_at = now() + interval '1 day', next_attempt_at = now() + interval '1 day' WHERE id = 9200002;
SELECT test.eq((SELECT jsonb_agg(x -> 'queue_id') FROM jsonb_array_elements(public.next_sync_batch(1, 200)) x), '[9200002, 9200003]'::jsonb,
  'a new row stamped in the future is sent at once after the clock moves back');
SELECT test.eq((SELECT created_at <= now() AND next_attempt_at <= now() FROM public.sync_queue WHERE id = 9200002), true,
  'and its future timestamps are clamped back to now()');
-- a retried row past the 5-minute max backoff is clamped too, while a normal 2-minute retry wait is untouched
UPDATE public.sync_queue SET status = 'pending', attempts = 2, next_attempt_at = now() + interval '1 day' WHERE id = 9200002;
SELECT test.eq((SELECT jsonb_agg(x -> 'queue_id') FROM jsonb_array_elements(public.next_sync_batch(1, 200)) x), '[9200002, 9200003]'::jsonb,
  'a retried row waiting more than 5 minutes in the future is clamped and sent');
UPDATE public.sync_queue SET status = 'pending', attempts = 1, next_attempt_at = now() + interval '2 minutes' WHERE id = 9200002;
SELECT test.eq(public.next_sync_batch(1, 200), '[]'::jsonb, 'a normal 2-minute retry backoff still waits');
UPDATE public.sync_queue SET status = 'in_progress', next_attempt_at = now() WHERE id IN (9200002, 9200003);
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
                              'public.next_system_errors(bigint,integer)', 'public.mark_system_errors_synced(bigint,bigint[])',
                              'public.carry_on_system_errors(bigint,bigint,bigint)']) f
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

-- THE NUMBERS CARRY ON (0203): a new PC's unsent rows are numbered after the cloud's highest, in order, no gap; sent rows and
-- another business's rows keep theirs; the next error goes on after them
SELECT test.expect_error($$SELECT public.carry_on_system_errors(1, 0, 5)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.carry_on_system_errors(1, 5, NULL)$$, 'INVALID_VALUE');
CREATE TEMP TABLE kept AS SELECT id_business, id, counter FROM public.system_error_log WHERE is_synced OR id_business <> 1;
SELECT public.log_system_error(2, 'api', 'CARRY', 'another business', '{}', 'info');
SELECT public.log_system_error(1, 'api', 'CARRY', m, '{}', 'info') FROM unnest(ARRAY['first', 'second']) WITH ORDINALITY u(m, o) ORDER BY o;
SELECT test.eq(public.carry_on_system_errors(1, 90000, 80000), 2, 'the two unsent rows');
SELECT public.log_system_error(1, 'api', 'CARRY', 'third', '{}', 'info');
SELECT test.eq((SELECT jsonb_agg(jsonb_build_array(error_message, id, counter) ORDER BY counter) FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CARRY'),
  '[["first", 90001, 80001], ["second", 90002, 80002], ["third", 90003, 80003]]'::jsonb, 'numbered after the cloud''s, and the next one after them');
SELECT test.eq((SELECT count(*) FROM kept k WHERE NOT EXISTS (SELECT 1 FROM public.system_error_log e
  WHERE e.origin = 'local' AND (e.id_business, e.id, e.counter) = (k.id_business, k.id, k.counter))), 0::bigint, 'no other row changed its number');
SELECT test.eq((SELECT max(counter) < 80000 FROM public.system_error_log WHERE id_business = 2), true, 'another business''s unsent row neither');

-- THE DAILY COMPARISON (0169, SYNC HEALTH RULE): once a day, only when nothing is in flight; each table that differs from
-- the cloud writes one SYNC_CHECKSUM_MISMATCH row; a change saved meanwhile throws the result away
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
UPDATE public.business_sync SET last_compared_day = NULL, is_log_download_done = false WHERE id_business IN (1, 2);
-- while the old Log rows are still copied, the check runs without the Log (0336; 0331 ran none at all then)
CREATE TEMP TABLE cmp0 AS SELECT public.start_sync_comparison(1) AS v;
SELECT test.eq((SELECT v ->> 'due' = 'true' AND NOT v -> 'tables' ? 'log' FROM cmp0), true, 'a check without the Log while it is copied');
-- the copy ends in the middle of the check: busy, never a false error, nothing saved (before 0331: INVALID_VALUE)
UPDATE public.business_sync SET is_log_download_done = true WHERE id_business IN (1, 2);
SELECT test.eq(public.finish_sync_comparison(1, (SELECT (v ->> 'queue_id')::bigint FROM cmp0),
  (SELECT pg_catalog.jsonb_object_agg(k, 'x') FROM cmp0, pg_catalog.jsonb_object_keys(v -> 'tables') k)),
  '{"status": "busy"}'::jsonb, 'the Log copy ended during the check: busy, tried again next hour');
SELECT test.eq((SELECT last_compared_day FROM public.business_sync WHERE id_business = 1), NULL::date, 'nothing saved');
SELECT test.expect_error($$SELECT public.finish_sync_comparison(1, 0, '{"log": "x"}')$$, 'INVALID_VALUE');
CREATE TEMP TABLE cmp AS SELECT public.start_sync_comparison(1) AS v;
-- the cloud's answer, as get_sync_checksum would give it for the same data
CREATE FUNCTION pg_temp.cloud(p jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_object_agg(k, public.fn_sync_checksum(k, 1, ARRAY(SELECT jsonb_array_elements_text(c)))) FROM jsonb_each(p -> 'tables') e(k, c) $$;
SELECT test.eq((SELECT v ->> 'due' || ' ' || (v ->> 'quiet') FROM cmp), 'true true', 'due the first time, and nothing waits');
SELECT test.eq((SELECT (v ->> 'queue_id')::bigint FROM cmp), (SELECT COALESCE(max(id), 0) FROM public.sync_queue WHERE id_business = 1), 'the newest queue id noted');
SELECT test.eq((SELECT v -> 'tables' ? 'place' AND v -> 'tables' ? 'product_img' AND v -> 'tables' ? 'log' FROM cmp), true,
  'every synced table, the Log too');
SELECT test.eq((SELECT v -> 'tables' -> 'product_img' ? 'local_path' OR NOT v -> 'tables' -> 'product_img' ? 'id_product' FROM cmp), false,
  'product_img without local_path, a path on this PC''s disk only');
SELECT test.eq((SELECT count(*) FROM jsonb_object_keys((SELECT v -> 'tables' FROM cmp)) k
                 WHERE NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_' || k || '_mirror_guard')), 0::bigint, 'only synced tables');
-- the cloud's answer is missing a table: refused, nothing saved
SELECT test.expect_error(format('SELECT public.finish_sync_comparison(1, %s, %L)', (SELECT v ->> 'queue_id' FROM cmp),
  (SELECT pg_temp.cloud(v) - 'place' FROM cmp)), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.finish_sync_comparison(1, %s, %L)', (SELECT v ->> 'queue_id' FROM cmp),
  (SELECT pg_temp.cloud(v) || '{"place": 5}' FROM cmp)), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.finish_sync_comparison(1, %s, NULL)', (SELECT v ->> 'queue_id' FROM cmp)), 'INVALID_VALUE');
-- a change saved meanwhile (a new queue row, even one already sent): thrown away, nothing logged, still due
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, payload, status, completed_at)
  VALUES (9400001, 1, 'place', 1, '{"id": 1}', 'completed', now());
SELECT test.eq((SELECT public.finish_sync_comparison(1, (v ->> 'queue_id')::bigint, pg_temp.cloud(v) || '{"place": "0:x"}') FROM cmp),
  '{"status": "busy"}'::jsonb, 'a change saved since the start: the result is thrown away');
UPDATE cmp SET v = public.start_sync_comparison(1);
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, payload) VALUES (9400002, 1, 'place', 1, '{"id": 1}');
SELECT test.eq((SELECT public.start_sync_comparison(1) ->> 'quiet'), 'false', 'a change waiting: not quiet');
SELECT test.eq((SELECT public.finish_sync_comparison(1, 9400002, pg_temp.cloud(v) || '{"place": "0:x"}') FROM cmp),
  '{"status": "busy"}'::jsonb, 'still waiting at the end: thrown away too');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE error_code = 'SYNC_CHECKSUM_MISMATCH'), 0::bigint, 'no alert from a busy check');
SELECT test.eq((SELECT last_compared_day FROM public.business_sync WHERE id_business = 1), NULL::date, 'and the day is not marked done');
DELETE FROM public.sync_queue WHERE id = 9400002;
-- the same on both sides: compared, nothing logged, done for today
UPDATE cmp SET v = public.start_sync_comparison(1);
SELECT test.eq((SELECT public.finish_sync_comparison(1, (v ->> 'queue_id')::bigint, pg_temp.cloud(v)) -> 'mismatches' FROM cmp), '[]'::jsonb,
  'the same data: no difference');
SELECT test.eq((SELECT last_compared_day FROM public.business_sync WHERE id_business = 1), public.fn_business_today(1), 'the day is marked done');
SELECT test.eq(public.start_sync_comparison(1), '{"due": false}'::jsonb, 'not due again the same day');
SELECT test.eq((SELECT last_compared_day FROM public.business_sync WHERE id_business = 2), NULL::date, 'another business''s day is its own');
-- the cloud differs on one table: one critical row with the table and both values
UPDATE public.business_sync SET last_compared_day = public.fn_business_today(1) - 1, is_log_download_done = true WHERE id_business = 1;
UPDATE cmp SET v = public.start_sync_comparison(1);
SELECT test.eq((SELECT v -> 'tables' ? 'log' FROM cmp), true, 'yesterday''s check: due again, the Log included once copied');
SELECT test.eq((SELECT public.finish_sync_comparison(1, (v ->> 'queue_id')::bigint, pg_temp.cloud(v) || '{"place": "3:abc"}') -> 'mismatches' FROM cmp),
  '["place"]'::jsonb, 'the table that differs');
SELECT test.eq((SELECT jsonb_build_object('severity', severity, 'source', error_source, 'table', table_name, 'cloud', error_details ->> 'cloud',
                  'local', error_details ->> 'local' = public.fn_sync_checksum('place', 1, ARRAY(SELECT jsonb_array_elements_text((SELECT v -> 'tables' -> 'place' FROM cmp)))))
                  FROM public.system_error_log WHERE error_code = 'SYNC_CHECKSUM_MISMATCH'),
  jsonb_build_object('severity', 'critical', 'source', 'sync', 'table', 'place', 'cloud', '3:abc', 'local', true),
  'one critical row: the table, the cloud''s value and this PC''s');
SELECT test.eq((SELECT id_business FROM public.system_error_log WHERE error_code = 'SYNC_CHECKSUM_MISMATCH'), 1::bigint, 'logged for its own business');
-- switched off, or locked for the switch to cloud (the SYNC BARRIER compares then): never due
UPDATE public.business_sync SET last_compared_day = NULL, is_replaced = true WHERE id_business = 1;
SELECT test.eq(public.start_sync_comparison(1), '{"due": false}'::jsonb, 'a switched-off PC does not compare');
UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = true WHERE id_business = 1;
SELECT test.eq(public.start_sync_comparison(1), '{"due": false}'::jsonb, 'nor during the switch to cloud');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1;
SELECT test.eq(public.start_sync_comparison(-1), '{"due": false}'::jsonb, 'nothing for a business that is not here');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r,
                 unnest(ARRAY['public.start_sync_comparison(bigint)', 'public.finish_sync_comparison(bigint,bigint,jsonb)',
                              'public.fn_sync_compare_columns(boolean)']) f
                 WHERE has_function_privilege(r, f, 'EXECUTE')), 0::bigint, 'no login may run the daily comparison');
SELECT test.eq(has_function_privilege('fasolya_local_server', 'public.fn_sync_compare_columns(boolean)', 'EXECUTE'), false,
  'the column list is internal');
DELETE FROM public.sync_queue WHERE id = 9400001;
DELETE FROM public.system_error_log WHERE error_code = 'SYNC_CHECKSUM_MISMATCH';
UPDATE public.business_sync SET last_compared_day = NULL, is_log_download_done = true WHERE id_business IN (1, 2);

-- THE MOVE BACK TO THE CLOUD (0172, SYNC BARRIER), the shop PC's side: lock only when the queue is nearly empty, the Log
-- here and no photo waiting; compare under the lock; repair once; refuse or finish; a stall unlocks after 5 minutes
CREATE TEMP TABLE bar_before AS SELECT (SELECT sync_type FROM public.business WHERE id = 1) AS t, (SELECT COALESCE(max(id), 0) FROM public.sync_queue) AS q;
UPDATE public.business_sync SET consecutive_failed_lockdowns = 0, last_lockdown_failure_at = NULL, is_log_download_done = true WHERE id_business = 1;
INSERT INTO public.product_img (id, id_business, id_product, local_path, cloud_path, is_uploaded)
  SELECT i, 1, p, 'products/x/1.webp', '1/products/' || p || '/' || i || '.webp', false
    FROM (SELECT nextval(pg_get_serial_sequence('public.product_img', 'id')) i, p FROM (SELECT min(id) p FROM public.product WHERE id_business = 1) x) y;
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'reason', 'PHOTOS', 'a photo still waiting to upload: wait, it could never go later');
CREATE TEMP TABLE bar_photos AS SELECT id FROM public.product_img WHERE id_business = 1 AND local_path IS NOT NULL AND NOT is_uploaded;
UPDATE public.product_img SET is_uploaded = true WHERE id IN (SELECT id FROM bar_photos);
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
UPDATE public.business_sync SET consecutive_failed_lockdowns = 0, last_lockdown_failure_at = NULL WHERE id_business = 1;
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, payload)
  SELECT 9500000 + g, 1, 'place', 1, '{"id": 1}' FROM generate_series(1, 101) g;
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'reason', 'DRAINING', 'more than 100 changes waiting: the restaurant keeps working');
DELETE FROM public.sync_queue WHERE id = 9500101;
-- 0284: the oldest change waiting was refused by the cloud (no paid time left, a row it refuses, no internet): nothing behind
-- it can go, so the move waits and the restaurant keeps working; once that change went, it locks as before
INSERT INTO public.sync_queue (id, id_business, table_name, record_id, payload) VALUES (9500000, 1, 'place', 1, '{"id": 1}');
SELECT public.fail_sync_row(1, 9500000, 'SUBSCRIPTION_EXPIRED: no paid time left');
SELECT test.eq(public.sync_barrier_lock(1, now()), '{"state": "waiting", "reason": "REFUSED", "pending": 101}'::jsonb,
  'the oldest change refused: the move waits, nothing could be sent under a lock');
SELECT test.eq((SELECT is_lockdown_mode FROM public.business_sync WHERE id_business = 1), false, 'the restaurant keeps working');
UPDATE public.sync_queue SET attempts = 0 WHERE id = 9500000;
SELECT public.fail_sync_row(1, 9500050, 'SYNC_ROW_FAILED: a row behind it');
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'reason', 'DRAINING', 'only the oldest decides: a refused row behind it is reached in order');
UPDATE public.sync_queue SET attempts = 0, next_attempt_at = now(), last_error = NULL WHERE id = 9500050;
UPDATE public.sync_queue SET attempts = 1 WHERE id = 9500000;
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE id = 9500000;   -- the cloud took it at last (paid)
UPDATE public.business_sync SET is_log_download_done = false WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'reason', 'LOG', 'the old Log rows still arriving: wait');
UPDATE public.business_sync SET is_log_download_done = true, consecutive_failed_lockdowns = 2, last_lockdown_failure_at = now() - interval '10 minutes'
 WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'reason', 'COOLDOWN', 'two timeouts in a row: not again within the hour');
UPDATE public.business_sync SET last_lockdown_failure_at = now() - interval '61 minutes' WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_lock(1, now()), '{"state": "locked", "pending": 100}'::jsonb, '100 waiting: locked');
SELECT test.eq((SELECT is_lockdown_mode::text || ' ' || switch_requested_to || ' ' || lockdown_pending_at_start FROM public.business_sync WHERE id_business = 1),
  'true cloud 100', 'the lock and how much it had to send');
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'state', 'locked', 'asked again: still locked, nothing new');
SELECT test.login(1, 1000);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'SYNC_LOCKDOWN');
RESET ROLE;
-- step 3: each change sent is progress; comparing before the end is refused
SELECT test.expect_error($$SELECT public.sync_barrier_compare(1, '{}')$$, 'SYNC_NOT_LOCKED');
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE id BETWEEN 9500001 AND 9500040;
SELECT test.eq(public.sync_barrier_progress(1, false) - 'tables', '{"state": "draining", "pending": 60, "total": 100}'::jsonb, '40 sent, 60 left of 100');
SELECT test.eq((SELECT lockdown_last_progress_count FROM public.business_sync WHERE id_business = 1), 60, 'progress noted');
-- step 5: no progress for 5 minutes: unlocked, counted, logged; the request stays
UPDATE public.business_sync SET lockdown_last_progress_at = now() + interval '1 day' WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_progress(1, false) ->> 'state', 'draining', 'a future progress time is pulled back, not timed out at once');
SELECT test.eq((SELECT lockdown_last_progress_at <= now() FROM public.business_sync WHERE id_business = 1), true,
  'backward clock correction (0406): lockdown_last_progress_at is clamped to now() so the 5-minute unlock still runs');
UPDATE public.business_sync SET lockdown_last_progress_at = now() - interval '6 minutes' WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_progress(1, true) ->> 'state', 'draining', 'busy comparing is progress too, never a stall');
UPDATE public.business_sync SET lockdown_last_progress_at = now() - interval '6 minutes' WHERE id_business = 1;
UPDATE public.business_sync SET lockdown_repaired_at = now() WHERE id_business = 1;   -- as if this lock's repair had been queued
SELECT test.eq(public.sync_barrier_progress(1, false) ->> 'state', 'timeout', '5 minutes without progress: unlocked');
SELECT test.eq((SELECT lockdown_repaired_at FROM public.business_sync WHERE id_business = 1), NULL::timestamptz,
  'the repair''s mark cleared with the lock (0334): the next move repairs again');
SELECT test.eq((SELECT is_lockdown_mode::text || ' ' || consecutive_failed_lockdowns || ' ' || switch_requested_to FROM public.business_sync WHERE id_business = 1),
  'false 3 cloud', 'unlocked, one more failure counted (2 before), the request still there');
SELECT test.eq((SELECT severity::text FROM public.system_error_log WHERE error_code = 'SYNC_BARRIER_TIMEOUT' AND id_business = 1), 'warning',
  'SYNC_BARRIER_TIMEOUT for the developer');
SELECT test.eq(public.sync_barrier_progress(1, false), '{"state": "unlocked"}'::jsonb, 'unlocked: nothing to follow');
-- locked again, everything sent: drained, with the tables to compare (the Log included)
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE id BETWEEN 9500001 AND 9500100;
UPDATE public.business_sync SET last_lockdown_failure_at = now() + interval '1 day' WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'reason', 'COOLDOWN', 'a third timeout: the hour''s pause again');
SELECT test.eq((SELECT last_lockdown_failure_at <= now() FROM public.business_sync WHERE id_business = 1), true,
  'backward clock correction (0406): last_lockdown_failure_at is clamped to now() so COOLDOWN never lasts a day');
UPDATE public.business_sync SET consecutive_failed_lockdowns = 0 WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'state', 'locked', 'locked again');
SELECT test.eq((SELECT v ->> 'state' || ' ' || (v -> 'tables' ? 'log') FROM (SELECT public.sync_barrier_progress(1, false) v) x), 'drained true',
  'nothing left: drained, the Log compared too');
-- step 4: compare; a table that differs is queued again once, whole
CREATE TEMP TABLE bar_cloud AS SELECT jsonb_object_agg(k, public.fn_sync_checksum(k, 1, ARRAY(SELECT jsonb_array_elements_text(c)))) AS v
  FROM jsonb_each(public.fn_sync_compare_columns(true)) e(k, c);
SELECT test.eq(public.sync_barrier_compare(1, (SELECT v FROM bar_cloud)), '{"mismatches": [], "repaired": false}'::jsonb, 'the same on both sides');
SELECT test.eq(public.sync_barrier_compare(1, (SELECT v || '{"place": "0:x"}' FROM bar_cloud)), '{"mismatches": ["place"], "repaired": false}'::jsonb, 'place differs, not repaired yet');
SELECT test.expect_error($$SELECT public.sync_barrier_compare(1, '{"place": "0:x"}')$$, 'INVALID_VALUE');
-- step 4b sends the tables that differ again in the order compare answers them: parents first (0325). Before: alphabetical,
-- so a booking went before its missing place, was refused, and the place waited behind it for good
SELECT test.eq(public.sync_barrier_compare(1, (SELECT v || '{"booking": "0:x", "place": "0:x"}' FROM bar_cloud)),
  '{"mismatches": ["place", "booking"], "repaired": false}'::jsonb, 'booking and place differ: place first');
SELECT test.eq(public.sync_barrier_compare(1, (SELECT v || '{"invoice": "0:x", "supplier": "0:x", "currency": "0:x"}' FROM bar_cloud)),
  '{"mismatches": ["currency", "supplier", "invoice"], "repaired": false}'::jsonb, 'an invoice after its supplier and its currency');
-- every table differs: each comes after every synced table it points to
CREATE TEMP TABLE bar_all AS SELECT ordinality AS pos, name FROM jsonb_array_elements_text(public.sync_barrier_compare(1,
  (SELECT jsonb_object_agg(k, '0:x') FROM jsonb_object_keys(public.fn_sync_compare_columns(true)) k)) -> 'mismatches') WITH ORDINALITY x(name, ordinality);
SELECT test.eq((SELECT count(*) FROM bar_all), (SELECT count(*) FROM jsonb_object_keys(public.fn_sync_compare_columns(true))),
  'every table differs: every table listed once');
SELECT test.eq((SELECT coalesce(string_agg(ch.relname || ' before ' || pa.relname, ', '), 'none')
                  FROM pg_constraint k JOIN pg_class ch ON ch.oid = k.conrelid JOIN pg_class pa ON pa.oid = k.confrelid
                  JOIN bar_all c ON c.name = ch.relname JOIN bar_all p ON p.name = pa.relname
                 WHERE k.contype = 'f' AND k.conrelid <> k.confrelid AND c.pos < p.pos), 'none',
  'no table comes before a table it points to');
SELECT test.eq(public.sync_barrier_requeue(1, 'place'), (SELECT count(*)::integer FROM public.place WHERE id_business = 1), 'every place row of Riva queued again');
SELECT test.eq((SELECT count(*) FROM public.sync_queue WHERE status = 'pending' AND table_name = 'place' AND id_business = 1 AND op = 'upsert'
                  AND payload ? 'number'), (SELECT count(*) FROM public.place WHERE id_business = 1), 'as whole rows, to be overwritten on the cloud');
-- the repair is marked done only by its last table (0334), so a PC that stops in the middle repairs again, whole; marked, it
-- holds through a restart (before, only in the worker's memory: a restart repaired twice, the restaurant locked meanwhile)
SELECT test.eq((SELECT lockdown_repaired_at FROM public.business_sync WHERE id_business = 1), NULL::timestamptz, 'not the last table: not marked');
SELECT test.eq(public.sync_barrier_requeue(1, 'currency', true) > 0, true, 'the last table');
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE table_name IN ('place', 'currency') AND status = 'pending';
SELECT test.eq(public.sync_barrier_compare(1, (SELECT v || '{"place": "0:x"}' FROM bar_cloud)), '{"mismatches": ["place"], "repaired": true}'::jsonb,
  'still differs after the repair: repaired, for this lock, read from the database');
-- a mark from an earlier lock never counts
UPDATE public.business_sync SET lockdown_repaired_at = lockdown_started_at - interval '1 second' WHERE id_business = 1;
SELECT test.eq(public.sync_barrier_compare(1, (SELECT v FROM bar_cloud)) ->> 'repaired', 'false', 'a mark from before this lock: not repaired');
UPDATE public.business_sync SET lockdown_repaired_at = now() WHERE id_business = 1;
SELECT test.expect_error($$SELECT public.sync_barrier_requeue(1, 'sync_queue')$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.sync_barrier_requeue(1, 'staff; drop table x')$$, 'INVALID_VALUE');
SELECT test.eq(public.sync_barrier_requeue(1, 'place') > 0, true, 'queued again (the repair''s rows waiting)');
SELECT test.expect_error($$SELECT public.sync_barrier_compare(1, '{}')$$, 'SYNC_NOT_LOCKED');
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE table_name = 'place' AND status = 'pending';
-- step 4c: still different after the repair: refused, unlocked, the developer told; not again until the owner asks again
SELECT test.expect_error($$SELECT public.sync_barrier_end(1, false, '{}')$$, 'INVALID_VALUE');
SELECT test.eq(public.sync_barrier_end(1, false, '{place}', '2026-12-14 21:03:00.123456+00'), '{"state": "refused"}'::jsonb, 'refused');
SELECT test.eq((SELECT error_details -> 'switch_requested_at' FROM public.system_error_log WHERE error_code = 'SYNC_CHECKSUM_MISMATCH' AND id_business = 1),
  to_jsonb(EXTRACT(EPOCH FROM '2026-12-14 21:03:00.123456+00'::timestamptz)), 'the refusal names the request it refuses, to the microsecond');
SELECT test.eq((SELECT is_lockdown_mode FROM public.business_sync WHERE id_business = 1), false, 'back to normal hybrid work');
SELECT test.eq((SELECT lockdown_repaired_at FROM public.business_sync WHERE id_business = 1), NULL::timestamptz, 'the repair''s mark cleared with the lock');
SELECT test.eq((SELECT severity::text || ' ' || (error_details ->> 'switch') || ' ' || (error_details -> 'tables' ->> 0) FROM public.system_error_log
                  WHERE error_code = 'SYNC_CHECKSUM_MISMATCH' AND id_business = 1), 'critical true place', 'critical, for the switch, with the table');
-- the PC's clock 4 minutes behind the cloud's: its refusal is stamped before the request it refuses. It is still this request's
-- (0326; before, the next round never saw it and locked, compared and refused again and again)
UPDATE public.system_error_log SET created_at = '2026-12-14 20:59:00+00' WHERE error_code = 'SYNC_CHECKSUM_MISMATCH' AND id_business = 1;
SELECT test.eq(public.sync_barrier_lock(1, '2026-12-14 21:03:00.123456+00') ->> 'state', 'refused', 'the same request, refused by a slow clock: not again');
-- a refusal written before 0326 names no request: still read by its time
UPDATE public.system_error_log SET error_details = error_details - 'switch_requested_at', created_at = '2026-12-14 21:04:00+00'
 WHERE error_code = 'SYNC_CHECKSUM_MISMATCH' AND id_business = 1;
SELECT test.eq(public.sync_barrier_lock(1, '2026-12-14 21:03:00.123456+00') ->> 'state', 'refused', 'an older refusal row: read by its time');
-- the PC's clock ahead of the cloud's: a refusal stamped after the owner's next request does not refuse that request
UPDATE public.system_error_log SET error_details = error_details || jsonb_build_object('switch_requested_at', EXTRACT(EPOCH FROM '2026-12-14 21:03:00.123456+00'::timestamptz)),
       created_at = '2026-12-14 22:00:00+00' WHERE error_code = 'SYNC_CHECKSUM_MISMATCH' AND id_business = 1;
SELECT test.expect_error($$SELECT public.sync_barrier_end(1, true, NULL)$$, 'SYNC_NOT_LOCKED');
-- the owner asks again after someone looked: locked; the copies match: moved for good
SELECT test.eq(public.sync_barrier_lock(1, '2026-12-14 21:30:00+00') ->> 'state', 'locked', 'a new request starts again, whatever the PC''s clock says');
SELECT test.eq(public.sync_barrier_end(1, true, NULL), '{"state": "moved"}'::jsonb, 'moved');
SELECT test.eq((SELECT sync_type::text FROM public.business WHERE id = 1) || ' ' || (SELECT is_lockdown_mode::text || ' ' || coalesce(switch_requested_to, 'none')
                  || ' ' || consecutive_failed_lockdowns FROM public.business_sync WHERE id_business = 1), 'cloud true none 0',
  'this PC is the cloud''s now: locked for good, the request done, the failures cleared');
SELECT test.eq(public.sync_barrier_end(1, true, NULL), '{"state": "moved"}'::jsonb, 'after a crash between the two steps, the same again');
SELECT test.eq(public.sync_barrier_lock(1, now()) ->> 'state', 'moved', 'and never locks again');
SELECT test.login(1, 1000);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'SYNC_LOCKDOWN');
RESET ROLE;
SELECT test.eq((SELECT is_lockdown_mode FROM public.business_sync WHERE id_business = 2), false, 'another business on this PC is untouched');
SELECT test.expect_error($$SELECT public.sync_barrier_lock(-1, now())$$, 'NOT_FOUND');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r,
                 unnest(ARRAY['public.sync_barrier_lock(bigint,timestamptz)', 'public.sync_barrier_progress(bigint,boolean)',
                              'public.sync_barrier_compare(bigint,jsonb)', 'public.sync_barrier_requeue(bigint,text,boolean)',
                              'public.sync_barrier_end(bigint,boolean,text[],timestamptz)']) f
                 WHERE has_function_privilege(r, f, 'EXECUTE')), 0::bigint, 'no login may run the move to the cloud');
-- put Riva back as she was (the lock first: every write to her rows is refused while it is on)
UPDATE public.business SET sync_type = (SELECT t FROM bar_before) WHERE id = 1;
UPDATE public.business_sync SET is_lockdown_mode = false, lockdown_started_at = NULL, lockdown_pending_at_start = NULL, lockdown_last_progress_at = NULL,
       lockdown_last_progress_count = NULL, switch_requested_to = NULL, consecutive_failed_lockdowns = 0, last_lockdown_failure_at = NULL,
       last_lockdown_failure_pending = NULL WHERE id_business = 1;
UPDATE public.product_img SET is_uploaded = false WHERE id IN (SELECT id FROM bar_photos);
DELETE FROM public.product_img WHERE local_path = 'products/x/1.webp';
DELETE FROM public.sync_queue WHERE id > (SELECT q FROM bar_before);
DELETE FROM public.system_error_log WHERE error_code IN ('SYNC_BARRIER_TIMEOUT', 'SYNC_CHECKSUM_MISMATCH');

-- OWNER PASSWORD FROM THE CLOUD (0175, OWNER PASSWORD FROM THE CLOUD RULE), the shop PC's side: the owner's row only, once
-- per request, every owner device logged out, a Log row; a password changed here after the request wins
CREATE TEMP TABLE pr_user AS SELECT username, password_hash FROM public.staff WHERE id_business = 1 AND is_admin;
-- the owner's username login, as a hybrid business always has it (LOCAL LOGIN RULE)
UPDATE public.staff SET username = 'riva_owner', password_hash = extensions.crypt('Old#Pass2026', extensions.gen_salt('bf', 4))
 WHERE id_business = 1 AND is_admin AND username IS NULL;
CREATE TEMP TABLE pr AS SELECT id, password_hash AS old FROM public.staff WHERE id_business = 1 AND is_admin;
CREATE TEMP TABLE pr_other AS SELECT id, password_hash FROM public.staff WHERE NOT (id_business = 1 AND is_admin) AND password_hash IS NOT NULL;
UPDATE public.business_sync SET pos_reset_at = NULL WHERE id_business = 1;
SELECT test.expect_error($$SELECT public.apply_owner_pos_password(1, 'New#Pass2026', now())$$, 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_owner_pos_password(1, %L, NULL)', extensions.crypt('New#Pass2026', extensions.gen_salt('bf', 4))), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_owner_pos_password(1, %L, now())', extensions.crypt('New#Pass2026', extensions.gen_salt('md5'))), 'INVALID_VALUE');
SELECT test.eq((SELECT password_hash FROM public.staff WHERE id_business = 1 AND is_admin), (SELECT old FROM pr), 'refused: nothing changed');
CREATE TEMP TABLE pr_req AS SELECT extensions.crypt('New#Pass2026', extensions.gen_salt('bf', 4)) AS h, now() - interval '2 hours' AS at;
SELECT test.eq(public.apply_owner_pos_password(1, (SELECT h FROM pr_req), (SELECT at FROM pr_req)), '{"applied": true}'::jsonb, 'applied');
SELECT test.eq((SELECT password_hash = extensions.crypt('New#Pass2026', password_hash) FROM public.staff WHERE id_business = 1 AND is_admin), true,
  'the owner logs in with the new password');
SELECT test.eq((SELECT login_valid_from > now() - interval '1 minute' FROM public.staff WHERE id_business = 1 AND is_admin), true,
  'every device logged in as the owner must log in again');
SELECT test.eq((SELECT count(*) FROM public.log WHERE id_business = 1 AND table_name = 'staff' AND record_id = (SELECT id FROM pr)
                  AND details ->> 'from' = 'cloud' AND (details ->> 'password_changed')::boolean), 1::bigint, 'one Log row: changed from the cloud');
SELECT test.eq((SELECT payload ->> 'password_hash' FROM public.sync_queue WHERE id_business = 1 AND table_name = 'staff' AND record_id = (SELECT id FROM pr)
                  AND status = 'pending' ORDER BY id DESC LIMIT 1), (SELECT password_hash FROM public.staff WHERE id_business = 1 AND is_admin),
  'and it syncs back to the cloud');
SELECT test.eq((SELECT count(*) FROM pr_other o JOIN public.staff s USING (id) WHERE s.password_hash IS DISTINCT FROM o.password_hash), 0::bigint,
  'nobody else''s password changed, in this business or another');
SELECT test.eq(public.apply_owner_pos_password(1, (SELECT h FROM pr_req), (SELECT at FROM pr_req)), '{"applied": false, "reason": "already"}'::jsonb,
  'the same request again (the confirmation was lost): nothing twice');
SELECT test.eq(public.apply_owner_pos_password(1, (SELECT h FROM pr_req), (SELECT at - interval '1 hour' FROM pr_req)) ->> 'reason', 'already', 'an older request: dropped');
SELECT test.eq((SELECT count(*) FROM public.log WHERE id_business = 1 AND table_name = 'staff' AND details ->> 'from' = 'cloud'), 1::bigint, 'still one Log row');
-- the owner changed it here an hour ago, after asking on the cloud 90 minutes ago: the PC's newer password stays
UPDATE public.staff SET login_valid_from = now() - interval '1 hour' WHERE id_business = 1 AND is_admin;
CREATE TEMP TABLE pr_now AS SELECT password_hash FROM public.staff WHERE id_business = 1 AND is_admin;
SELECT test.eq(public.apply_owner_pos_password(1, extensions.crypt('Other#Pass2026', extensions.gen_salt('bf', 4)), now() - interval '90 minutes'),
  '{"applied": false, "reason": "newer_here"}'::jsonb, 'a password changed here after the request wins');
SELECT test.eq((SELECT password_hash FROM public.staff WHERE id_business = 1 AND is_admin), (SELECT password_hash FROM pr_now), 'kept');
-- the PC's clock is wrong (LOCAL CLOCK RULE): the change is dated with the corrected time the PC gives (app.login_now, set by
-- shop-pc/server/src/database/db.ts), the time its logins carry. Before, the database's own wrong clock: a day ahead, the owner's new logins
-- were refused until the next day
UPDATE public.business_sync SET pos_reset_at = NULL WHERE id_business = 1;
SELECT test.eq(public.fn_login_time() = now(), true, 'nothing given: the database''s own clock');
SELECT set_config('app.login_now', '2031-01-01 10:00:00+00', false);
SELECT test.eq(public.apply_owner_pos_password(1, extensions.crypt('Other#Pass2026', extensions.gen_salt('bf', 4)), now() - interval '30 minutes') ->> 'applied',
  'true', 'applied with the PC''s corrected time');
SELECT test.eq((SELECT login_valid_from FROM public.staff WHERE id_business = 1 AND is_admin), '2031-01-01 10:00:00+00'::timestamptz,
  'the owner''s devices are logged out as of the corrected time');
SELECT set_config('app.login_now', '', false);
UPDATE public.staff SET login_valid_from = now() - interval '1 hour' WHERE id_business = 1 AND is_admin;   -- as before this test
-- moving to the cloud (locked): refused, it waits on the cloud
UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1;
SELECT test.expect_error(format('SELECT public.apply_owner_pos_password(1, %L, now())', extensions.crypt('Other#Pass2026', extensions.gen_salt('bf', 4))), 'SYNC_LOCKDOWN');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1;
SELECT test.expect_error(format('SELECT public.apply_owner_pos_password(-1, %L, now())', extensions.crypt('x', extensions.gen_salt('bf', 4))), 'NOT_FOUND');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r
                 WHERE has_function_privilege(r, 'public.apply_owner_pos_password(bigint,text,timestamptz)', 'EXECUTE')), 0::bigint,
  'no login may put a password on the owner''s row');
-- put Riva back
UPDATE public.staff SET username = (SELECT username FROM pr_user), password_hash = (SELECT password_hash FROM pr_user), login_valid_from = NULL
 WHERE id_business = 1 AND is_admin;
UPDATE public.business_sync SET pos_reset_at = NULL WHERE id_business = 1;
DELETE FROM public.sync_queue WHERE id > (SELECT q FROM bar_before);

-- UNSENT CHANGES (0176): on a switched-off PC, the actions that never reached the cloud, a bill's on one card; the LOG READ
-- RULE decides whose; nothing already sent; only on a switched-off PC
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
SELECT test.login(1, 1);   -- the owner
SET ROLE authenticated;
CREATE TEMP TABLE un_bill AS SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS id;
RESET ROLE;
INSERT INTO public.log (id_business, table_name, record_id, action, details, id_staff) VALUES (1, 'expenditure', 1, 'insert', '{"amount": 10000}', 4);   -- Sara's expense
SELECT test.expect_error($$SELECT public.list_unsent_changes()$$, 'INVALID_VALUE');   -- still sending: no list
UPDATE public.business_sync SET is_replaced = true WHERE id_business = 1;
SET ROLE authenticated;
CREATE TEMP TABLE un_owner AS SELECT public.list_unsent_changes() AS v;
RESET ROLE;
SELECT test.eq((SELECT (v ->> 'total')::int >= 2 FROM un_owner), true, 'the owner sees every unsent action');
-- a Log row queued twice (the move back to the cloud queued it again, sync_barrier_requeue) shows once (0332; before, twice)
INSERT INTO public.sync_queue (id_business, table_name, record_id, payload)
  SELECT id_business, 'log', record_id, payload FROM public.sync_queue
   WHERE id_business = 1 AND table_name = 'log' AND status <> 'completed' ORDER BY id DESC LIMIT 1;
SET ROLE authenticated;
SELECT test.eq((SELECT public.list_unsent_changes() ->> 'total' FROM un_owner), (SELECT v ->> 'total' FROM un_owner),
  'a Log row queued twice shows once');
RESET ROLE;
SELECT test.eq((SELECT count(*) FROM un_owner, jsonb_array_elements(v -> 'cards') c WHERE (c ->> 'id_reservation')::bigint = (SELECT id FROM un_bill)
                  AND c ->> 'order_type' = 'takeaway' AND c ->> 'opened_at' IS NOT NULL
                  AND EXISTS (SELECT 1 FROM jsonb_array_elements(c -> 'entries') e WHERE e ->> 'table_name' = 'reservation')), 1::bigint,
  'the new bill is one card, with its kind and opening time');
SELECT test.eq((SELECT e -> 'currency' ->> 'code' IS NOT NULL AND e ->> 'username' = 'sara1' FROM un_owner, jsonb_array_elements(v -> 'cards') c,
                  jsonb_array_elements(c -> 'entries') e WHERE e ->> 'table_name' = 'expenditure'), true,
  'Sara''s expense: a card of its own, with who and the currency');
SELECT test.eq((SELECT bool_and((e ->> 'created_at')::timestamptz >= (SELECT (v -> 'cards' -> 0 -> 'entries' -> 0 ->> 'created_at')::timestamptz FROM un_owner))
                  FROM un_owner, jsonb_array_elements(v -> 'cards') c, jsonb_array_elements(c -> 'entries') e), true, 'oldest first');
-- Sara (no view_reports) sees only her own
SELECT test.login(1, 4);
SET ROLE authenticated;
SELECT test.eq((SELECT jsonb_agg(e ->> 'table_name') FROM jsonb_array_elements(public.list_unsent_changes() -> 'cards') c, jsonb_array_elements(c -> 'entries') e),
  '["expenditure"]'::jsonb, 'a waiter sees only their own actions (LOG READ RULE)');
RESET ROLE;
-- what reached the cloud is not on the list
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE table_name = 'log' AND status <> 'completed'
   AND record_id IN (SELECT id FROM public.log WHERE table_name = 'expenditure' AND id_staff = 4 AND id_business = 1);
SET ROLE authenticated;
SELECT test.eq(public.list_unsent_changes() ->> 'total', '0', 'sent before the switch-off: not on the list');
RESET ROLE;
-- refused: no staff login, a suspended person, another business on this PC sees none of Riva's
SELECT set_config('request.jwt.claims', '{"sub": "aaaaaaaa-0000-0000-0000-000000000001", "role": "authenticated"}', false);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.list_unsent_changes()$$, 'NO_PERMISSION');
RESET ROLE;
-- (a switched-off PC takes no write, so the suspension is set with the switch-off undone for a moment)
UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1;
UPDATE public.staff SET is_active = false WHERE id_business = 1 AND id = 4;
UPDATE public.business_sync SET is_replaced = true WHERE id_business = 1;
SELECT test.login(1, 4);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.list_unsent_changes()$$, 'STAFF_INACTIVE');
RESET ROLE;
UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1;
UPDATE public.staff SET is_active = true WHERE id_business = 1 AND id = 4;
SELECT test.eq(has_function_privilege('anon', 'public.list_unsent_changes()', 'EXECUTE'), false, 'never for anon');
UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1;

-- PHOTOS ON THE SHOP PC (0180, IMAGE SYNC RULE): a photo added here is sent only after its row reached the cloud; only a
-- login that may add photos may put its file here, and only while it waits; sent once, lost once, never during the move
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
SELECT id AS ph_adam FROM public.staff WHERE id_business = 2 AND is_admin \gset
SELECT test.login(1, 1);
SET ROLE authenticated;
CREATE TEMP TABLE ph AS SELECT (public.add_product_image(1001, false) ->> 'id')::bigint AS id;
RESET ROLE;
CREATE TEMP TABLE ph_row AS SELECT x FROM jsonb_array_elements(public.list_product_images(1)) x WHERE (x ->> 'id')::bigint = (SELECT id FROM ph);
SELECT test.eq((SELECT x ->> 'local_path' FROM ph_row), 'products/1001/' || (SELECT id FROM ph) || '.webp', 'the PC''s list: where its file goes');
SELECT test.eq((SELECT (x ->> 'queued')::boolean AND NOT (x ->> 'is_uploaded')::boolean FROM ph_row), true, 'its row has not reached the cloud yet: the file waits');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(public.list_product_images(1)) x
                 WHERE NOT EXISTS (SELECT 1 FROM public.product_img i WHERE i.id_business = 1 AND i.id = (x ->> 'id')::bigint)), 0::bigint,
  'only Riva''s photos');
-- may this login put the file here?
SET ROLE authenticated;
SELECT test.eq(public.check_photo_upload((SELECT id FROM ph)) ->> 'cloud_path', '1/products/1001/' || (SELECT id FROM ph) || '.webp',
  'the owner may put its file here');
RESET ROLE;
SELECT test.login(1, 1000);   -- a waiter without manage_menu
SET ROLE authenticated;
SELECT test.expect_error(format('SELECT public.check_photo_upload(%s)', (SELECT id FROM ph)), 'NO_PERMISSION');
RESET ROLE;
SELECT test.login(2, :ph_adam);   -- another business's owner
SET ROLE authenticated;
SELECT test.expect_error(format('SELECT public.check_photo_upload(%s)', (SELECT id FROM ph)), 'NOT_FOUND');
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub": "aaaaaaaa-0000-0000-0000-000000000001", "role": "authenticated"}', false);
SET ROLE authenticated;
SELECT test.expect_error(format('SELECT public.check_photo_upload(%s)', (SELECT id FROM ph)), 'NO_PERMISSION');   -- not a staff login
RESET ROLE;
SELECT test.eq(has_function_privilege('anon', 'public.check_photo_upload(bigint)', 'EXECUTE'), false, 'never for anon');
-- sent: once its row reached the cloud, the worker sends the file, then marks it; that mark goes to the cloud too
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
SELECT test.eq((SELECT (x ->> 'queued')::boolean FROM jsonb_array_elements(public.list_product_images(1)) x WHERE (x ->> 'id')::bigint = (SELECT id FROM ph)),
  false, 'its row reached the cloud: the file may go');
SELECT test.eq(public.mark_product_image_sent(2, (SELECT id FROM ph)), '{"marked": false}'::jsonb, 'another business''s PC marks nothing of Riva''s');
SELECT test.eq(public.mark_product_image_sent(1, (SELECT id FROM ph)), '{"marked": true}'::jsonb, 'marked sent');
SELECT test.eq((SELECT is_uploaded FROM public.product_img WHERE id_business = 1 AND id = (SELECT id FROM ph)), true, 'uploaded');
SELECT test.eq((SELECT count(*) FROM public.sync_queue WHERE id_business = 1 AND table_name = 'product_img' AND record_id = (SELECT id FROM ph)
                  AND status = 'pending' AND (payload ->> 'is_uploaded')::boolean), 1::bigint, 'and the cloud hears it, so customers see the photo');
SELECT test.eq(public.mark_product_image_sent(1, (SELECT id FROM ph)), '{"marked": false}'::jsonb, 'a second mark (a retry) changes nothing');
SELECT test.eq(public.mark_product_image_lost(1, (SELECT id FROM ph)), '{"marked": false}'::jsonb, 'a photo the cloud has is never lost');
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT test.expect_error(format('SELECT public.check_photo_upload(%s)', (SELECT id FROM ph)), 'NOT_FOUND');   -- sent: its file is never replaced here
-- lost: a photo whose file never arrived
CREATE TEMP TABLE ph_lost AS SELECT (public.add_product_image(1001, false) ->> 'id')::bigint AS id;
RESET ROLE;
CREATE TEMP TABLE ph_errors AS SELECT count(*) AS n FROM public.system_error_log WHERE id_business = 1 AND error_code = 'IMAGE_LOST';
SELECT test.eq(public.mark_product_image_lost(1, (SELECT id FROM ph_lost)), '{"marked": true}'::jsonb, 'marked lost');
SELECT test.eq((SELECT local_path IS NULL AND NOT is_uploaded FROM public.product_img WHERE id_business = 1 AND id = (SELECT id FROM ph_lost)), true,
  'no path any more: the worker stops, the move back to the cloud does not wait, the Menu page says lost');
SELECT test.eq((SELECT count(*) - (SELECT n FROM ph_errors) FROM public.system_error_log WHERE id_business = 1 AND error_code = 'IMAGE_LOST'
                  AND record_id = (SELECT id FROM ph_lost) AND (error_details ->> 'id_product')::bigint = 1001), 1::bigint, 'one IMAGE_LOST row for the developer');
SELECT test.eq(public.mark_product_image_lost(1, (SELECT id FROM ph_lost)), '{"marked": false}'::jsonb, 'lost once');
SELECT test.eq(public.mark_product_image_sent(1, (SELECT id FROM ph_lost)), '{"marked": false}'::jsonb, 'a lost photo is never marked sent');
-- moving to the cloud (locked): nothing is marked
UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1;
SELECT test.expect_error(format('SELECT public.mark_product_image_sent(1, %s)', (SELECT id FROM ph)), 'SYNC_LOCKDOWN');
SELECT test.expect_error(format('SELECT public.mark_product_image_lost(1, %s)', (SELECT id FROM ph)), 'SYNC_LOCKDOWN');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1;
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r,
                  unnest(ARRAY['public.list_product_images(bigint)', 'public.mark_product_image_sent(bigint,bigint)',
                               'public.mark_product_image_lost(bigint,bigint)']) f
                 WHERE has_function_privilege(r, f, 'EXECUTE')), 0::bigint, 'the worker''s three functions are never a login''s');
DELETE FROM public.product_img WHERE id_business = 1 AND id IN ((SELECT id FROM ph), (SELECT id FROM ph_lost));
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';

-- A CUSTOMER'S "ASK FOR THE BILL" ON THE SHOP PC (0185): the bill lights "Wants bill", the first time kept; never a closed
-- bill, a bill of no business here, a time in the future, or an ask the waiter already answered after it
SELECT test.login(1, 1);
SET ROLE authenticated;
CREATE TEMP TABLE br AS SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS id;
RESET ROLE;
SELECT test.eq(public.apply_bill_request(1, (SELECT id FROM br), now() - interval '2 minutes'), '{"applied": true}'::jsonb, 'the customer''s ask reaches the bill');
SELECT test.eq((SELECT bill_requested_at < now() FROM public.reservation WHERE id_business = 1 AND id = (SELECT id FROM br)), true, 'at the time they asked');
CREATE TEMP TABLE br_first AS SELECT bill_requested_at AS at FROM public.reservation WHERE id_business = 1 AND id = (SELECT id FROM br);
SELECT test.eq(public.apply_bill_request(1, (SELECT id FROM br), now() - interval '1 minute') ->> 'applied', 'true', 'asked again: fine');
SELECT test.eq((SELECT bill_requested_at FROM public.reservation WHERE id_business = 1 AND id = (SELECT id FROM br)), (SELECT at FROM br_first), 'the first time kept');
SELECT test.eq((SELECT count(*) FROM public.sync_queue WHERE id_business = 1 AND table_name = 'reservation' AND record_id = (SELECT id FROM br)
                  AND status = 'pending' AND payload ->> 'bill_requested_at' IS NOT NULL), 1::bigint, 'and it goes to the cloud with the bill');
-- the waiter brought the bill and took the mark off; an ask from before that arrives late (the shop's internet was down)
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT public.set_bill_request((SELECT id FROM br), false);
RESET ROLE;
SELECT test.eq(public.apply_bill_request(1, (SELECT id FROM br), now() - interval '1 minute') ->> 'reason', 'cleared_after', 'an ask the waiter already answered: dropped');
SELECT test.eq((SELECT bill_requested_at IS NULL FROM public.reservation WHERE id_business = 1 AND id = (SELECT id FROM br)), true, 'the table stays unlit');
SELECT test.eq(public.apply_bill_request(1, (SELECT id FROM br), now() + interval '1 minute') ->> 'applied', 'true', 'a new ask after that: lit again');
SELECT test.eq(public.apply_bill_request(2, (SELECT id FROM br) + 100000, now()) ->> 'reason', 'not_found', 'a bill of no business here: nothing');
SELECT test.expect_error(format('SELECT public.apply_bill_request(1, %s, now() + interval ''1 hour'')', (SELECT id FROM br)), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_bill_request(1, %s, NULL)', (SELECT id FROM br)), 'INVALID_VALUE');
UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1;
SELECT test.expect_error(format('SELECT public.apply_bill_request(1, %s, now())', (SELECT id FROM br)), 'SYNC_LOCKDOWN');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1;
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r
                 WHERE has_function_privilege(r, 'public.apply_bill_request(bigint,bigint,timestamptz)', 'EXECUTE')), 0::bigint,
  'no login marks a bill for a customer');
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';

-- A CUSTOMER'S ONLINE PAYMENT ON THE SHOP PC (0301, ONLINE PAYMENT GATEWAY RULE point 7): the cloud's paid payment goes on the
-- bill as a card payment with no staff member, once per cloud payment (taken again after a lost "taken" mark: the same answer,
-- no second row); never on a closed bill or one not here; only the shop PC program's role calls it
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS op_bill \gset
SELECT public.send_order(gen_random_uuid(), :op_bill, '[{"id_product":1001,"quantity":1}]');
RESET ROLE;
SELECT id AS op_cur FROM public.currency WHERE id_business = 1 AND is_base \gset
SELECT final_total AS op_total FROM public.reservation WHERE id_business = 1 AND id = :op_bill \gset
SELECT public.apply_online_payment(1, 812, :op_bill, 6000, :op_cur, 'zaincash') AS op_r \gset
SELECT test.eq(:'op_r'::jsonb ->> 'applied', 'true', 'Sara''s 6,000 paid with ZainCash goes on the bill');
SELECT test.eq((SELECT row(type, payment_method, amount, id_staff, note)::text FROM public.reservation_transaction
                 WHERE id_business = 1 AND id = (:'op_r'::jsonb ->> 'id_reservation_transaction')::bigint),
               row('payment', 'card', 6000.000, NULL::bigint, 'ZainCash · online payment 812')::text,
               'a card payment, no staff member, the provider and the cloud''s payment in its note');
SELECT test.eq((SELECT paid FROM public.reservation WHERE id_business = 1 AND id = :op_bill), 6000.000, 'the cashier sees 6,000 paid');
SELECT test.eq((SELECT count(*) FROM public.sync_queue WHERE id_business = 1 AND table_name = 'reservation_transaction'
                  AND record_id = (:'op_r'::jsonb ->> 'id_reservation_transaction')::bigint AND status = 'pending'), 1::bigint, 'and it goes to the cloud');
SELECT test.eq(public.apply_online_payment(1, 812, :op_bill, 6000, :op_cur, 'zaincash'), :'op_r'::jsonb, 'taken again (the "taken" mark was lost): the same answer');
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :op_bill), 1::bigint, 'one payment row, never two');
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, 812, %s, 7000, %s, %L)', :op_bill, :op_cur, 'zaincash'), 'REQUEST_KEY_REUSED');
-- FastPay's payment for the rest: the note says FastPay
SELECT test.eq(public.apply_online_payment(1, 813, :op_bill, :op_total - 6000, :op_cur, 'fastpay') ->> 'applied', 'true', 'the rest paid with FastPay');
SELECT test.eq((SELECT final_total - paid FROM public.reservation WHERE id_business = 1 AND id = :op_bill), 0.000, 'nothing left');
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :op_bill
                  AND note = 'FastPay · online payment 813' AND payment_method = 'card'), 1::bigint, 'its card payment says FastPay');
-- a closed bill records an 'overpayment' on reservation_transaction (0426); a bill not here writes nothing
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT public.close_bill(gen_random_uuid(), :op_bill);
RESET ROLE;
SELECT public.apply_online_payment(1, 814, :op_bill, 500, :op_cur, 'qicard') AS op_814 \gset
SELECT test.eq(:'op_814'::jsonb ->> 'applied', 'true', 'a closed bill records the late online payment as an overpayment (0426)');
SELECT test.eq((SELECT row(type, payment_method, amount, note)::text FROM public.reservation_transaction
                 WHERE id_business = 1 AND id = (:'op_814'::jsonb ->> 'id_reservation_transaction')::bigint),
               row('overpayment', 'card', 500.000, 'Qi Card · online payment 814')::text, 'closed bill overpayment row saved');
SELECT test.eq(public.apply_online_payment(1, 815, :op_bill + 100000, 500, :op_cur, 'qicard'), '{"applied": false, "reason": "not_found"}'::jsonb, 'a bill not here: nothing');
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND note = 'Qi Card · online payment 815'), 0::bigint, 'no row for missing bill');
-- FOR GOOD (0344, audit #7): the internet stays down more than 2 days after the payments went on the bill, so the nightly
-- cleanup deletes their request keys; the cloud lists them again, and online_payment_taken answers the first answer again.
-- Fails on the old code: 812 went on the bill a second time.
UPDATE public.request_key SET created_at = now() - interval '3 days'
 WHERE id_business = 1 AND function_name = 'apply_online_payment';
SELECT public.cleanup_request_keys();
SELECT test.eq((SELECT count(*) FROM public.request_key WHERE id_business = 1 AND function_name = 'apply_online_payment'), 0::bigint,
  'the keys are gone after 2 days');
SELECT test.eq(public.apply_online_payment(1, 812, :op_bill, 6000, :op_cur, 'zaincash'), :'op_r'::jsonb,
  'taken again 3 days later: the same answer');
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND note = 'ZainCash · online payment 812'),
  1::bigint, 'still one payment row for it');
SELECT test.eq(public.apply_online_payment(1, 814, :op_bill, 500, :op_cur, 'qicard'), :'op_814'::jsonb,
  'a closed-bill overpayment taken again 3 days later returns the same answer');
SELECT test.eq(public.apply_online_payment(1, 815, :op_bill + 100000, 500, :op_cur, 'qicard'), '{"applied": false, "reason": "not_found"}'::jsonb,
  'a payment that went on no row is answered the same too');
SELECT test.eq((SELECT count(*) FROM public.online_payment_taken WHERE id_business = 1 AND id_customer_online_payment IN (812, 813, 814, 815)),
  4::bigint, 'every payment taken is kept, applied or not');
SELECT test.eq((SELECT result FROM public.online_payment_taken WHERE id_business = 1 AND id_customer_online_payment = 812), :'op_r'::jsonb,
  'with its answer');
SELECT test.eq((SELECT count(*) FROM public.online_payment_taken WHERE id_business = 2), 0::bigint, 'nothing for Adam (BUSINESS ISOLATION RULE)');
-- a bill's payment is never taken again as a debt payment: refused while its key lives, the bill's answer after
SELECT test.expect_error(format('SELECT public.apply_online_debt_payment(1, 812, %s, 1, 100, %s, %L)', :op_bill, :op_cur, 'zaincash'), 'REQUEST_KEY_REUSED');
UPDATE public.request_key SET created_at = now() - interval '3 days'
 WHERE id_business = 1 AND function_name = 'apply_online_payment';
SELECT public.cleanup_request_keys();
SELECT test.eq(public.apply_online_debt_payment(1, 812, :op_bill, 1, 100, :op_cur, 'zaincash'), :'op_r'::jsonb,
  'the same payment as a debt payment after its key is gone: the bill''s answer, nothing written');
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND note LIKE '%online payment 812'),
  1::bigint, 'still one row');
-- the table holds the rule itself (DATABASE IS THE GATE RULE), and no login reads or writes it
SELECT test.expect_error($$INSERT INTO public.online_payment_taken (id_business, id_customer_online_payment, result) VALUES (1, 812, '{}')$$, '23505');
SELECT test.expect_error($$INSERT INTO public.online_payment_taken (id_business, id_customer_online_payment, result) VALUES (1, 0, '{}')$$, '23514');
SELECT test.expect_error($$INSERT INTO public.online_payment_taken (id_business, id_customer_online_payment, result) VALUES (1, 990, NULL)$$, '23502');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_local_server']) r, unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE']) pr
                 WHERE has_table_privilege(r, 'public.online_payment_taken', pr)), 0::bigint, 'no login reads, writes or deletes it');
SELECT test.eq(has_table_privilege('fasolya_api', 'public.online_payment_taken', 'DELETE'), false, 'never deleted, not even by the functions');
-- refused: no provider it knows, no amount, no ids, a currency not of this business, while moving back to the cloud
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS op_bill2 \gset
RESET ROLE;
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, 820, %s, 500, %s, %L)', :op_bill2, :op_cur, 'paypal'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, 821, %s, 0, %s, %L)', :op_bill2, :op_cur, 'zaincash'), 'NEGATIVE_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, 822, %s, -5, %s, %L)', :op_bill2, :op_cur, 'zaincash'), 'NEGATIVE_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, NULL, %s, 500, %s, %L)', :op_bill2, :op_cur, 'zaincash'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, 823, NULL, 500, %s, %L)', :op_cur, 'zaincash'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, 824, %s, 500, %s, %L)', :op_bill2,
  (SELECT max(id) + 1000 FROM public.currency), 'zaincash'), 'NOT_FOUND');   -- no currency of this business
UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1;
SELECT test.expect_error(format('SELECT public.apply_online_payment(1, 825, %s, 500, %s, %L)', :op_bill2, :op_cur, 'zaincash'), 'SYNC_LOCKDOWN');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1;
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :op_bill2), 0::bigint, 'no refusal wrote a row');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r
                 WHERE has_function_privilege(r, 'public.apply_online_payment(bigint,bigint,bigint,numeric,bigint,text)', 'EXECUTE')), 0::bigint,
  'no login puts an online payment on a bill');
SELECT test.eq(has_function_privilege('fasolya_local_server', 'public.apply_online_payment(bigint,bigint,bigint,numeric,bigint,text)', 'EXECUTE'), true,
  'only the shop PC program''s role');

-- GIVEN BACK ON THE SHOP PC (0304, ONLINE PAYMENT GATEWAY RULE point 10): Qi Card's 500 (814) came after the bill closed, so
-- it is on no bill; the cashier gives it back. Here the drawer goes down (in cash) and the Log names who did it, once per cloud
-- payment (tried again after its answer was lost: the first answer, the drawer not lowered twice); a drawer without the cash
-- refuses it (the program tries it before the cloud is told, 0340); only the shop PC program's role calls it
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT public.record_add_take_money(gen_random_uuid(), 1000, :op_cur);
RESET ROLE;
SELECT balance AS gb_drawer FROM public.business_summary WHERE id_business = 1 AND id_currency = :op_cur \gset
SELECT public.record_online_payment_given_back(1, 1000, 814, 500, :op_cur, 'qicard', true) AS gb_r \gset
SELECT test.eq(:'gb_r'::jsonb ->> 'from_drawer', 'true', 'Qi Card''s 500 given back in cash');
SELECT test.eq((SELECT row(amount, id_staff, note)::text FROM public.add_take_money
                 WHERE id_business = 1 AND id = (:'gb_r'::jsonb ->> 'id_add_take_money')::bigint),
               row(-500.000, 1000::bigint, 'Qi Card · online payment 814 given back')::text, 'the drawer''s take-out, by the waiter, with its note');
SELECT test.eq((SELECT balance FROM public.business_summary WHERE id_business = 1 AND id_currency = :op_cur), :gb_drawer - 500, 'the drawer shows 500 less');
SELECT test.eq((SELECT row(action, id_staff, details ->> 'status', details ->> 'from_drawer')::text FROM public.log
                 WHERE id_business = 1 AND table_name = 'customer_online_payment' AND record_id = 814),
               row('update', 1000::bigint, 'refunded', 'true')::text, 'the Log says who gave it back, and how');
SELECT test.eq((SELECT count(*) FROM public.sync_queue WHERE id_business = 1 AND table_name = 'add_take_money' AND status = 'pending'
                  AND record_id = (:'gb_r'::jsonb ->> 'id_add_take_money')::bigint), 1::bigint, 'and the take-out goes to the cloud');
SELECT test.eq(public.record_online_payment_given_back(1, 1000, 814, 500, :op_cur, 'qicard', false), :'gb_r'::jsonb,
  'tried again (the cloud was not reached), through the app this time: the first answer');
SELECT test.eq((SELECT count(*) FROM public.add_take_money WHERE id_business = 1 AND note = 'Qi Card · online payment 814 given back'), 1::bigint,
  'the drawer lowered once');
SELECT test.eq((SELECT count(*) FROM public.log WHERE id_business = 1 AND table_name = 'customer_online_payment' AND record_id = 814), 1::bigint, 'one Log row');
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, 814, 700, %s, %L, true)', :op_cur, 'qicard'), 'REQUEST_KEY_REUSED');
-- through the provider's own app: nothing leaves the drawer, the Log still says who
SELECT test.eq(public.record_online_payment_given_back(1, 1000, 815, 500, :op_cur, 'qicard', false), '{"from_drawer": false, "id_add_take_money": null}'::jsonb,
  'Qi Card''s other 500 given back through its app');
SELECT test.eq((SELECT balance FROM public.business_summary WHERE id_business = 1 AND id_currency = :op_cur), :gb_drawer - 500, 'the drawer did not move');
SELECT test.eq((SELECT details ->> 'from_drawer' FROM public.log WHERE id_business = 1 AND table_name = 'customer_online_payment' AND record_id = 815),
  'false', 'the Log says through the app');
-- refused, nothing written: more cash than the drawer holds, a provider it does not know, no amount, no choice, a staff member
-- not here or switched off, while moving back to the cloud
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, 816, %s, %s, %L, true)', :gb_drawer + 1000, :op_cur, 'zaincash'), 'INSUFFICIENT_FUNDS');
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, 817, 500, %s, %L, true)', :op_cur, 'paypal'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, 817, 0, %s, %L, true)', :op_cur, 'zaincash'), 'NEGATIVE_VALUE');
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, 817, 500, %s, %L, NULL)', :op_cur, 'zaincash'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, NULL, 500, %s, %L, true)', :op_cur, 'zaincash'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 999999, 817, 500, %s, %L, true)', :op_cur, 'zaincash'), 'NOT_FOUND');
UPDATE public.staff SET is_active = false WHERE id_business = 1 AND id = 1000;
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, 817, 500, %s, %L, true)', :op_cur, 'zaincash'), 'STAFF_INACTIVE');
UPDATE public.staff SET is_active = true WHERE id_business = 1 AND id = 1000;
UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1;
SELECT test.expect_error(format('SELECT public.record_online_payment_given_back(1, 1000, 817, 500, %s, %L, true)', :op_cur, 'zaincash'), 'SYNC_LOCKDOWN');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1;
SELECT test.eq((SELECT count(*) FROM public.log WHERE id_business = 1 AND table_name = 'customer_online_payment' AND record_id IN (816, 817)), 0::bigint,
  'no refusal wrote a Log row');
SELECT test.eq((SELECT count(*) FROM public.add_take_money WHERE id_business = 1 AND note LIKE '%online payment 81_ given back'), 1::bigint,
  'nor a take-out');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r
                 WHERE has_function_privilege(r, 'public.record_online_payment_given_back(bigint,bigint,bigint,numeric,bigint,text,boolean)', 'EXECUTE')), 0::bigint,
  'no login records a payment given back');
SELECT test.eq(has_function_privilege('fasolya_local_server', 'public.record_online_payment_given_back(bigint,bigint,bigint,numeric,bigint,text,boolean)', 'EXECUTE'), true,
  'only the shop PC program''s role');
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';

-- A DEBT PAID ONLINE, ON THE SHOP PC (0320, ONLINE PAYMENT GATEWAY RULE point 12): the cloud's paid payment of Ahmed's debt goes
-- on that debt as a card debt payment with no staff member, once per cloud payment; a payment bigger than what is still owed
-- (the cashier took cash meanwhile), or for a bill or customer not here, goes on none; only the shop PC program's role calls it.
-- Before 0320 the PC put it on the closed bill as a bill's payment, which a closed bill refuses: the debt stayed owed.
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS od_bill \gset
SELECT public.send_order(gen_random_uuid(), :od_bill, '[{"id_product":1001,"quantity":1}]');
SELECT (public.find_or_create_business_customer('Ahmed online', '07700008888') ->> 'id')::bigint AS od_ahmed \gset
SELECT public.close_bill(gen_random_uuid(), :od_bill, 'debt', p_id_business_customer => :od_ahmed);
RESET ROLE;
SELECT debt AS od_owed FROM public.business_customer WHERE id_business = 1 AND id = :od_ahmed \gset
SELECT public.apply_online_debt_payment(1, 830, :od_bill, :od_ahmed, :od_owed - 100, :op_cur, 'zaincash') AS od_r \gset
SELECT test.eq(:'od_r'::jsonb ->> 'applied', 'true', 'Ahmed''s debt paid with ZainCash, all but 100');
SELECT test.eq((SELECT row(type, payment_method, amount, id_business_customer, id_staff, note)::text FROM public.reservation_transaction
                 WHERE id_business = 1 AND id = (:'od_r'::jsonb ->> 'id_reservation_transaction')::bigint),
               row('debt_payment', 'card', :od_owed - 100, :od_ahmed, NULL::bigint, 'ZainCash · online payment 830')::text,
               'a card debt payment on Ahmed, no staff member, the provider and the cloud''s payment in its note');
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :od_ahmed), 100.000, 'his debt is 100');
SELECT test.eq((SELECT paid - final_total FROM public.reservation WHERE id_business = 1 AND id = :od_bill), 0.000, 'the closed bill still balances');
SELECT test.eq((SELECT count(*) FROM public.sync_queue WHERE id_business = 1 AND table_name = 'reservation_transaction'
                  AND record_id = (:'od_r'::jsonb ->> 'id_reservation_transaction')::bigint AND status = 'pending'), 1::bigint, 'and it goes to the cloud');
SELECT test.eq(public.apply_online_debt_payment(1, 830, :od_bill, :od_ahmed, :od_owed - 100, :op_cur, 'zaincash'), :'od_r'::jsonb,
  'taken again (the "taken" mark was lost): the same answer');
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :od_bill AND type = 'debt_payment'),
  1::bigint, 'one debt payment, never two');
SELECT test.expect_error(format('SELECT public.apply_online_debt_payment(1, 830, %s, %s, 50, %s, %L)', :od_bill, :od_ahmed, :op_cur, 'zaincash'), 'REQUEST_KEY_REUSED');
-- FOR GOOD (0344, audit #7): Ahmed's payment 830 taken again after the internet was down 3 days and its key was deleted.
-- Fails on the old code: the second take answered "not_owed" here (only 100 was left), and on a debt still big enough it came
-- off a second time.
UPDATE public.request_key SET created_at = now() - interval '3 days'
 WHERE id_business = 1 AND function_name = 'apply_online_debt_payment';
SELECT public.cleanup_request_keys();
SELECT test.eq(public.apply_online_debt_payment(1, 830, :od_bill, :od_ahmed, :od_owed - 100, :op_cur, 'zaincash'), :'od_r'::jsonb,
  'taken again 3 days later: the same answer');
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :od_ahmed), 100.000, 'his debt is still 100');
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :od_bill AND type = 'debt_payment'),
  1::bigint, 'still one debt payment');
SELECT public.apply_online_debt_payment(1, 831, :od_bill, :od_ahmed, 101, :op_cur, 'qicard') AS od_831 \gset
SELECT test.eq(:'od_831'::jsonb ->> 'applied', 'true',
  'more than the 100 still owed: recorded as overpayment on the debt''s reservation (0426)');
SELECT test.eq((SELECT row(type, payment_method, amount, note)::text FROM public.reservation_transaction
                 WHERE id_business = 1 AND id = (:'od_831'::jsonb ->> 'id_reservation_transaction')::bigint),
               row('overpayment', 'card', 101.000, 'Qi Card · online payment 831 · Ahmed online')::text,
               'overpayment row on the reservation names the provider, try, and customer');
SELECT test.eq(public.apply_online_debt_payment(1, 832, :od_bill, :od_ahmed + 100000, 50, :op_cur, 'qicard') ->> 'applied', 'false', 'a customer not here: nothing');
SELECT test.eq(public.apply_online_debt_payment(1, 833, :od_bill + 100000, :od_ahmed, 50, :op_cur, 'qicard') ->> 'applied', 'false', 'a bill not here: nothing');
SELECT test.expect_error(format('SELECT public.apply_online_debt_payment(1, 834, %s, %s, 50, %s, %L)', :od_bill, :od_ahmed, :op_cur, 'paypal'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_debt_payment(1, 835, %s, %s, 0, %s, %L)', :od_bill, :od_ahmed, :op_cur, 'zaincash'), 'NEGATIVE_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_debt_payment(1, 836, %s, NULL, 50, %s, %L)', :od_bill, :op_cur, 'zaincash'), 'INVALID_VALUE');
SELECT test.expect_error(format('SELECT public.apply_online_debt_payment(1, NULL, %s, %s, 50, %s, %L)', :od_bill, :od_ahmed, :op_cur, 'zaincash'), 'INVALID_VALUE');
UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1;
SELECT test.expect_error(format('SELECT public.apply_online_debt_payment(1, 837, %s, %s, 50, %s, %L)', :od_bill, :od_ahmed, :op_cur, 'zaincash'), 'SYNC_LOCKDOWN');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1;
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :od_ahmed), 100.000, 'no refusal changed the debt');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login']) r
                 WHERE has_function_privilege(r, 'public.apply_online_debt_payment(bigint,bigint,bigint,bigint,numeric,bigint,text)', 'EXECUTE')), 0::bigint,
  'no login puts an online payment on a debt');
SELECT test.eq(has_function_privilege('fasolya_local_server', 'public.apply_online_debt_payment(bigint,bigint,bigint,bigint,numeric,bigint,text)', 'EXECUTE'), true,
  'only the shop PC program''s role');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_local_server']) r
                 WHERE has_function_privilege(r, 'public.fn_take_online_debt_payment(bigint,bigint,bigint,numeric,bigint,text)', 'EXECUTE')), 0::bigint,
  'the inner step is never called directly');
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';

-- A DEBT ON THE SHOP PC (0235, DEBT CONFIRMED FIRST RULE; replaced the check of who joined, 0210): on a customer with the
-- app only from a debt request they confirmed, as the cloud said for this save (app.bill_debts, set by the shop PC program
-- from read_bill_debts); a customer without the app as always, nothing asked
CREATE FUNCTION pg_temp.dj(p_bill bigint, p_requests jsonb) RETURNS text LANGUAGE sql AS
  $$ SELECT set_config('app.bill_debts', jsonb_build_object('id_reservation', p_bill, 'requests', p_requests)::text, false) $$;
CREATE FUNCTION pg_temp.req(p_id int, p_status text, p_who text, p_amount bigint, p_name text DEFAULT NULL, p_phone text DEFAULT NULL)
  RETURNS jsonb LANGUAGE sql AS
  $$ SELECT jsonb_build_object('id', p_id, 'status', p_status, 'id_customer', '5a5a5a5a-0000-4000-8000-00000000000' || p_who, 'amount', p_amount,
                               'name', p_name, 'phone', p_phone) $$;
GRANT EXECUTE ON FUNCTION pg_temp.dj(bigint, jsonb), pg_temp.req(int, text, text, bigint, text, text) TO authenticated;
INSERT INTO public.business_customer (id_business, name, id_customer) VALUES
  (1, 'Sara (app)', '5a5a5a5a-0000-4000-8000-000000000001'), (1, 'Lana (app)', '5a5a5a5a-0000-4000-8000-000000000002');
SELECT id AS dj_sara FROM public.business_customer WHERE id_business = 1 AND id_customer = '5a5a5a5a-0000-4000-8000-000000000001' \gset
SELECT id AS dj_lana FROM public.business_customer WHERE id_business = 1 AND id_customer = '5a5a5a5a-0000-4000-8000-000000000002' \gset
SELECT test.login(1, 1);
SET ROLE authenticated;
SELECT (public.find_or_create_business_customer('Omar', '07700009999') ->> 'id')::bigint AS dj_omar \gset
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS dj_bill \gset
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS dj_bill2 \gset
SELECT public.send_order(gen_random_uuid(), :dj_bill, '[{"id_product":1001,"quantity":1}]');
SELECT public.send_order(gen_random_uuid(), :dj_bill2, '[{"id_product":1001,"quantity":1}]');
-- a business customer with the app, chosen by hand: refused before anything is asked of the cloud
SELECT test.expect_error(format('SELECT public.close_bill(gen_random_uuid(), %s, ''debt'', p_id_business_customer => %s)', :dj_bill, :dj_sara), 'DEBT_NEEDS_CONFIRMATION');
SELECT format('SELECT public.close_bill(%L, %s, ''debt'', p_id_debt_request => 505)', gen_random_uuid(), :dj_bill) AS dj_close \gset
SELECT test.expect_error(:'dj_close', 'DEBT_NEEDS_INTERNET');   -- nobody asked the cloud
SELECT pg_temp.dj(:dj_bill2, jsonb_build_array(pg_temp.req(505, 'confirmed', '1', 15000, 'Sara Saleh', '07701112222')));
SELECT test.expect_error(:'dj_close', 'DEBT_NEEDS_INTERNET');   -- the answer was about another bill
SELECT pg_temp.dj(:dj_bill, jsonb_build_array(pg_temp.req(505, 'pending', '1', 15000)));
SELECT test.expect_error(:'dj_close', 'DEBT_NOT_CONFIRMED');     -- Sara has not answered yet
SELECT pg_temp.dj(:dj_bill, jsonb_build_array(pg_temp.req(505, 'denied', '1', 15000)));
SELECT test.expect_error(:'dj_close', 'DEBT_DENIED');            -- Sara said no
SELECT pg_temp.dj(:dj_bill, jsonb_build_array(pg_temp.req(505, 'removed', '1', 15000)));
SELECT test.expect_error(:'dj_close', 'NOT_FOUND');              -- staff took it back
SELECT pg_temp.dj(:dj_bill, '[]');
SELECT test.expect_error(:'dj_close', 'NOT_FOUND');              -- not a request of this bill
SELECT pg_temp.dj(:dj_bill, jsonb_build_array(pg_temp.req(505, 'confirmed', '1', 9000, 'Sara Saleh', '07701112222')));
SELECT test.expect_error(:'dj_close', 'DEBT_AMOUNT_CHANGED');    -- she agreed to 9,000, the bill leaves 15,000
RESET ROLE;
SELECT test.eq((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :dj_bill), 0::bigint, 'refused: nothing saved');
SELECT test.eq((SELECT discharged_at IS NULL FROM public.reservation WHERE id_business = 1 AND id = :dj_bill), true, 'the bill stays open');
SELECT pg_temp.dj(:dj_bill, jsonb_build_array(pg_temp.req(505, 'confirmed', '1', 15000, 'Sara Saleh', '07701112222')));
SET ROLE authenticated;
:dj_close;
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :dj_sara), 15000::bigint, 'Sara confirmed: her debt is saved');
SELECT test.eq((SELECT phone_number FROM public.business_customer WHERE id_business = 1 AND id = :dj_sara), '07701112222', 'the phone she shared is on her row');
SELECT test.eq((SELECT id_debt_request FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :dj_bill AND type = 'debt'), 505::bigint,
  'the debt names the request she confirmed');
SELECT id AS dj_row FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = :dj_bill AND type = 'debt' \gset
SELECT set_config('app.bill_debts', '', false);
:dj_close;   -- "Try again" after a lost reply: the saved answer, with nothing asked of the cloud
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :dj_sara), 15000::bigint, 'the retry saved nothing twice');
-- moving it to another customer: Lana has the app and never confirmed it; Omar has no app
SELECT test.expect_error(format('SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, %s, NULL, NULL, NULL, ''it was Lana'')', :dj_row, :dj_lana), 'DEBT_NEEDS_CONFIRMATION');
SELECT public.correct_transaction(gen_random_uuid(), :dj_row, NULL, :dj_omar, NULL, NULL, NULL, 'it was Omar');
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :dj_omar), 15000::bigint, 'a customer without the app: nothing asked');
-- an app customer the business does not have yet: added under the name they confirmed with, unless it is another's; then
-- the full name staff type
SELECT pg_temp.dj(:dj_bill2, jsonb_build_array(pg_temp.req(506, 'confirmed', '3', 15000, 'omar', '07703334444')));
SELECT test.expect_error(format('SELECT public.close_bill(gen_random_uuid(), %s, ''debt'', p_id_debt_request => 506)', :dj_bill2), 'CUSTOMER_NAME_TAKEN');
SELECT public.close_bill(gen_random_uuid(), :dj_bill2, 'debt', p_id_debt_request => 506, p_name => 'Omar Hadi');
SELECT test.eq((SELECT name || '|' || phone_number FROM public.business_customer WHERE id_business = 1 AND id_customer = '5a5a5a5a-0000-4000-8000-000000000003'),
  'Omar Hadi|07703334444', 'the new app customer under the full name staff typed, with the phone they shared');
RESET ROLE;
SELECT set_config('app.bill_debts', '', false);
-- the table itself refuses it, whatever function writes it (DATABASE IS THE GATE RULE)
SELECT test.expect_error(format('INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, type, amount, id_business_customer, id_staff, exchange_rate, amount_in_base_currency)
  VALUES (1, %s, 1000, ''debt'', 15000, %s, 1, 1, 15000)', :dj_bill2, :dj_sara), 'DEBT_NEEDS_CONFIRMATION');
SELECT test.expect_error(format('INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, type, amount, id_business_customer, id_staff, exchange_rate, amount_in_base_currency, id_debt_request)
  VALUES (1, %s, 1000, ''debt'', 15000, %s, 1, 1, 15000, 507)', :dj_bill2, :dj_sara), 'DEBT_NEEDS_INTERNET');
UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE status <> 'completed';
\endif
