-- sql_test/attack/28_trigger_rights.sql — category E06: every trigger function runs with its own rights (SECURITY
-- DEFINER, owned by fasolya_api, SET search_path = ''), as 0014 set them all. Why: logins write no table directly
-- (WRITE-FLOW RULE); a trigger running with the caller's rights is refused for every waiter. Example: a migration copied
-- from a trigger file without the SECURITY DEFINER line (11 files lacked it until 2026-11-27) would make closing a bill
-- on a customer's tab fail with permission denied, and nothing else would notice.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT is((SELECT coalesce(string_agg(p.proname, ', ' ORDER BY p.proname), '') FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.prorettype = 'trigger'::regtype AND NOT p.prosecdef), '',
  'E06 guard: no trigger function runs with the caller''s rights');
SELECT is((SELECT coalesce(string_agg(p.proname, ', ' ORDER BY p.proname), '') FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.prorettype = 'trigger'::regtype
              AND (pg_get_userbyid(p.proowner) <> 'fasolya_api'
                   OR NOT coalesce(p.proconfig @> ARRAY['search_path=""'], false))), '',
  'E06 guard: every trigger function is owned by fasolya_api with an empty search_path');

SELECT * FROM finish();
ROLLBACK;
