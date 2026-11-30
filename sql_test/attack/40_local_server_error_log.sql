-- sql_test/attack/40_local_server_error_log.sql — who may write the developer's error log (WHO LOGS A FAILED ACTION, 0155):
-- on the local database the local server program's role, fasolya_local_server; on the cloud, where that role is a shop
-- PC's login, nobody but the function owners. Also 27_local_server_role.sql (Q12) checks every function this role may
-- call is SECURITY DEFINER, which 0154 makes true for log_system_error. Ends with a catalog guard so no other login role gets it later.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.local() RETURNS boolean LANGUAGE sql AS
  $$ SELECT pg_catalog.to_regclass('public.sync_queue') IS NOT NULL $$;   -- sync_queue exists only on the local database
CREATE FUNCTION pg_temp.sig() RETURNS text LANGUAGE sql AS
  $$ SELECT 'public.log_system_error(bigint, public.error_source, text, text, jsonb, public.error_severity, text, bigint, bigint, uuid)' $$;

-- L00: it writes the log with its owner's rights (0154), so no caller ever needs a right on system_error_log
SELECT ok((SELECT prosecdef FROM pg_proc WHERE oid = pg_temp.sig()::regprocedure), 'L00 log_system_error is SECURITY DEFINER');
SELECT ok(NOT has_table_privilege('fasolya_local_server', 'public.system_error_log', 'INSERT')
          AND NOT has_table_privilege('fasolya_local_server', 'public.system_error_log', 'SELECT'),
  'L00 the local server program has no right on the log table itself (RPC ONLY RULE)');

-- L01: the local server program may write it on the local database, and only there
SELECT is(has_function_privilege('fasolya_local_server', pg_temp.sig(), 'EXECUTE'), pg_temp.local(),
  'L01 fasolya_local_server may write the error log on the local database only (on the cloud it is a shop PC''s login)');

-- L02: allowed on the local database: one row, numbered after the last one of that business
SELECT CASE WHEN pg_temp.local() THEN atk.allowed('{"role":"fasolya_local_server"}',
  $$SELECT public.log_system_error(901, 'api', 'NO_RATE', 'no USD rate', '{"function":"record_payment"}', 'critical', 'currency', 1001, 5001)$$,
  'L02 allowed: the local server logs a failed payment') ELSE pass('L02 (local database only)') END;
SELECT CASE WHEN pg_temp.local() THEN is((SELECT count(*) FROM public.system_error_log WHERE id_business = 901 AND error_code = 'NO_RATE'), 1::bigint,
  'L02 the row is saved') ELSE pass('L02 (local database only)') END;

-- L03: refused for every login: a staff member, the owner, the login check's role, a visitor
SELECT atk.refused(r, $$SELECT public.log_system_error(901, 'api', 'FAKE', 'fake alert', '{}', 'critical')$$, '42501',
  'L03 refused: ' || (r ->> 'role') || COALESCE(' staff ' || (r ->> 'id_staff'), '') || ' writes a fake alert')
  FROM unnest(ARRAY[atk.staff(901, 5003), atk.owner(901), '{"role":"fasolya_login"}'::jsonb]) r;
SELECT CASE WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon')
  THEN atk.refused(atk.anon(), $$SELECT public.log_system_error(901, 'api', 'FAKE', 'x', '{}', 'critical')$$, '42501', 'L03 refused: a visitor')
  ELSE pass('L03 (no anon role here)') END;

-- L04 GUARD: no role but the function owners and (local only) the local server program may call it
SELECT is((SELECT string_agg(r.rolname, ', ' ORDER BY r.rolname) FROM pg_roles r
            WHERE has_function_privilege(r.oid, pg_temp.sig(), 'EXECUTE') AND NOT r.rolsuper
              -- the two function-owner roles: fasolya_sync_apply logs a failed sync row inside apply_sync_batch
              AND r.rolname NOT IN ('fasolya_api', 'fasolya_sync_apply', 'postgres', 'supabase_admin')
              AND NOT (r.rolname = 'fasolya_local_server' AND pg_temp.local())
              AND NOT pg_has_role(r.oid, 'fasolya_api', 'USAGE')), NULL,
  'L04 GUARD no other role may write the developer''s error log');

SELECT * FROM finish();
ROLLBACK;
