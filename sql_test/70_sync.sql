-- sql_test/70_sync.sql — the cloud only: Adam's business becomes hybrid; its cloud copy refuses staff writes; its active
-- local server's pushes are applied in order, a retry is skipped, an id collision is caught; a forged row of another
-- business stops the batch, a row for a table that never syncs is dropped and logged, an old server is refused.
SELECT current_setting('app.origin') = 'cloud' AS is_cloud \gset
\if :is_cloud
SELECT id AS adam_owner FROM public.staff WHERE id_business = 2 AND is_admin \gset
SELECT test.login(2, :adam_owner);
SET ROLE authenticated;
SELECT public.approve_local_server('cccccccc-0000-0000-0000-000000000001');
RESET ROLE;
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 2;    -- as SWITCH FROM CLOUD TO HYBRID step 2 does
SELECT test.login(2, :adam_owner);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(1000, 'on_site')$$, 'HYBRID_READ_ONLY');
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
-- a server the owner replaced is refused
SELECT set_config('request.jwt.claims', '{"login_kind": "sync", "id_business": 2, "id_local_server": "dddddddd-0000-0000-0000-000000000009", "sub": "cccccccc-0000-0000-0000-0000000000ff"}', false);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.apply_sync_batch('[]')$$, 'SERVER_REPLACED');
RESET ROLE;
SELECT test.eq(public.fn_sync_checksum('place', 2, ARRAY['id', 'number', 'status']) = public.fn_sync_checksum('place', 2, ARRAY['status', 'number', 'id']), true,
  'checksum does not depend on the order the columns are listed');
\endif
