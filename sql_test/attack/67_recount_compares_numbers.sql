-- sql_test/attack/67_recount_compares_numbers.sql — NUMBERS ARE COMPARED AS NUMBERS (0247): no database function compares two
-- values taken out of JSON as text ("->>" on both sides), because 0 and 0.000 are the same number but not the same text. A
-- compare that is meant to be text says so by casting both sides (::text), which this guard lets through.
-- Fails before 0247: the nightly recount (fn_reconcile_fix) compared a closed bill's true total with its true paid amount
-- that way, so a bill balanced at 0 was called unbalanced and never repaired (its own test: sql_test/60_nightly_jobs.sql).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- RC01 catalog guard: every function of the database, today's and every future one
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~* '->>\s*''[a-z_]+''\s*\)?\s*(<>|!=|<=|>=|=|<|>|is\s+(not\s+)?distinct\s+from)\s*\(?\s*[a-z_.]+\s*->>'),
  NULL, 'RC01 no function compares two values taken out of JSON as text (fails before 0247: fn_reconcile_fix)');

SELECT * FROM finish();
ROLLBACK;
