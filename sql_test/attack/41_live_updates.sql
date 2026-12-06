-- sql_test/attack/41_live_updates.sql — the local server's live updates (0156): the database's wake-up on channel
-- sync_queue carries the business, the table and the change only, never the row. Why it matters: Postgres lets ANY
-- session LISTEN to ANY channel, so a payload with the row would hand a staff member's or a customer's row to whoever
-- listens. The local wake-up exists only on the local database; on the cloud this file checks there is none at all.
-- Who receives which change is checked by shop-pc/server/src/tests/server.int.test.ts (only the tablet's own business).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.notifies() RETURNS text[] LANGUAGE sql AS $$
  SELECT ARRAY(SELECT p.oid::regprocedure::text FROM pg_proc p
                WHERE p.pronamespace = 'public'::regnamespace AND p.prosrc ~ 'pg_notify' ORDER BY 1) $$;

-- W01 GUARD: the only function that sends a NOTIFY is the sync wake-up (local), so no other one can leak a row this way
SELECT is(pg_temp.notifies(),
  CASE WHEN pg_catalog.to_regclass('public.sync_queue') IS NOT NULL THEN ARRAY['fn_sync_enqueue()'] ELSE ARRAY[]::text[] END,
  'W01 GUARD only the local sync wake-up sends a NOTIFY');

-- W02: and it never sends the row (v_row, NEW, OLD) in its payload
SELECT ok(NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
                        AND p.prosrc ~ 'pg_notify\([^;]*(v_row|NEW|OLD)\s*(::text)?\s*\)\s*;'),
  'W02 no NOTIFY payload is a whole row');

SELECT * FROM finish();
ROLLBACK;
