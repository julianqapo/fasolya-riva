-- sql_test/attack/58_error_log_numbers.sql — a new or emptied shop PC numbers its errors from 1, where the cloud holds the PC
-- before it (0202, SYSTEM ERROR LOG SYNC RULE, THE NUMBERS CARRY ON): such a row is never answered "saved" while it is not;
-- the same row sent twice is only confirmed; nothing already here is changed, and no other business is read or touched.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc, atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000902') AS other \gset
-- 902's own shop PC: asked, then approved
UPDATE public.business_sync SET pending_local_server = 'bbbbbbbb-0000-4000-8000-000000000902', pending_requested_by = 5001,
       pending_requested_at = now() WHERE id_business = 902;
UPDATE public.business_sync SET id_local_server = pending_local_server, pending_local_server = NULL, pending_requested_by = NULL,
       pending_requested_at = NULL WHERE id_business = 902;
-- one row as the shop PC sends it; p_at is the second it happened
CREATE FUNCTION pg_temp.e(p_id bigint, p_counter bigint, p_message text, p_at integer) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('id', p_id, 'counter', p_counter, 'error_source', 'sync', 'error_code', 'TEST', 'error_message', p_message,
    'severity', 'critical', 'created_at', '2026-12-01 00:00:00+00'::timestamptz + make_interval(secs => p_at)) $$;
CREATE FUNCTION pg_temp.push(p_login jsonb, VARIADIC p_rows jsonb[]) RETURNS jsonb LANGUAGE sql AS $$
  SELECT atk.val(p_login, format('SELECT public.push_system_errors(%L)', to_jsonb(p_rows))) $$;
CREATE FUNCTION pg_temp.held(p_biz bigint) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(id || ':' || counter || ' ' || error_message, ', ' ORDER BY counter) FROM public.system_error_log WHERE origin = 'local' AND id_business = p_biz $$;

-- E01 allowed: the old PC's rows; sent again (its answer was lost): confirmed, once here
SELECT is(pg_temp.push(:'pc', pg_temp.e(1, 1, 'old 1', 1), pg_temp.e(2, 2, 'old 2', 2)), '{"accepted": [1, 2]}'::jsonb, 'E01 saved');
SELECT is(pg_temp.push(:'pc', pg_temp.e(1, 1, 'old 1', 1), pg_temp.e(2, 2, 'old 2', 2), pg_temp.e(4, 3, 'old 3', 3)), '{"accepted": [1, 2, 4]}'::jsonb,
  'E01 the same rows again with a new one: all here');
SELECT is(pg_temp.held(901), '1:1 old 1, 2:2 old 2, 4:3 old 3', 'E01 each once');

-- E02 a new PC's rows under the same numbers: not "accepted", nothing saved, the highest numbers answered
SELECT is(pg_temp.push(:'pc', pg_temp.e(1, 1, 'new 1', 61)), '{"accepted": [], "last": {"id": 4, "counter": 3}}'::jsonb, 'E02 the new PC''s error 1 is not the old one''s');
SELECT is(pg_temp.push(:'pc', pg_temp.e(3, 3, 'new 3', 63)), '{"accepted": [], "last": {"id": 4, "counter": 3}}'::jsonb, 'E02 a free id with a used counter: the same answer, never a failed push');
SELECT is(pg_temp.push(:'pc', pg_temp.e(1, 1, 'new 1', 61), pg_temp.e(9, 9, 'new 9', 69)), '{"accepted": [], "last": {"id": 4, "counter": 3}}'::jsonb,
  'E02 one clash holds the whole push back, so the order is kept');
SELECT is(pg_temp.push(:'pc', pg_temp.e(2, 2, 'old 2', 2), pg_temp.e(3, 3, 'new 3', 63)), '{"accepted": [2], "last": {"id": 4, "counter": 3}}'::jsonb,
  'E02 only the row really here is confirmed');
SELECT is(pg_temp.held(901), '1:1 old 1, 2:2 old 2, 4:3 old 3', 'E02 nothing saved, nothing overwritten');
-- E03 numbered after them, they are saved
SELECT is(pg_temp.push(:'pc', pg_temp.e(5, 4, 'new 1', 61), pg_temp.e(6, 5, 'new 3', 63)), '{"accepted": [5, 6]}'::jsonb, 'E03 carried on: saved');

-- E04 each business has its own numbers: 902's PC starts from 1 and neither sees nor meets 901's
SELECT is(pg_temp.push(:'other', pg_temp.e(1, 1, 'their 1', 1)), '{"accepted": [1]}'::jsonb, 'E04 another business is not told 901''s numbers');
SELECT is(pg_temp.held(901), '1:1 old 1, 2:2 old 2, 4:3 old 3, 5:4 new 1, 6:5 new 3', 'E04 901 untouched');
-- E05 the cloud's own rows have their own numbers
SELECT public.log_system_error(902, 'api', 'CLOUD', 'the cloud''s own', '{}', 'info') FROM generate_series(1, 3);
SELECT is(pg_temp.push(:'other', pg_temp.e(2, 2, 'their 2', 2)), '{"accepted": [2]}'::jsonb, 'E05 the cloud''s rows never clash with the PC''s');
-- E06 refused: no shop PC, a replaced one
SELECT atk.refused(l, format('SELECT public.push_system_errors(%L)', jsonb_build_array(pg_temp.e(7, 6, 'x', 70))), c, 'E06 refused: ' || c)
  FROM (VALUES (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.owner(901), 'NO_PERMISSION'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000999'), 'SERVER_REPLACED')) v(l, c);
SELECT is(atk.val(:'pc', $$SELECT public.push_system_errors('[]')$$), '{"accepted": null}'::jsonb, 'E07 nothing sent, nothing saved');
-- E08 the table itself refuses a number used twice, past the function (DATABASE IS THE GATE)
SELECT throws_ok($$INSERT INTO public.system_error_log (origin, id_business, id, error_source, error_code, error_message, severity, counter)
  VALUES ('local', 901, 77, 'sync', 'X', 'x', 'info', 1)$$, '23505', NULL, 'E08 a counter used twice');

SELECT * FROM finish();
ROLLBACK;
