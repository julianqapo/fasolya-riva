-- 0442_remove_dead_legacy_rpcs_both
--
-- RUNS ON: both
-- WHAT:    Drops the three dead legacy functions present on both servers (fn_business_has_records,
--          fn_jsonb_trim_scale, fn_sync_checksum) and revokes stale EXECUTE grants from fasolya_local_server
--          on the five internal nightly-job helpers (fn_reconcile_find, fn_reconcile_fix,
--          make_monthly_snapshots, cleanup_request_keys, cleanup_login_attempts).
-- WHY:     fn_business_has_records has been unused since 0011, fn_jsonb_trim_scale since 0240, and
--          fn_sync_checksum since 2026-12-19; since 0128 run_daily_jobs runs only as the database owner,
--          so fasolya_local_server never calls the five internal job helpers (owner, 2026-12-27; REMOVE UNUSED LEGACY CODE).
-- SAFE:    Drops only dead internal helpers and tightens least-privilege grants on internal job helpers;
--          run_daily_jobs continues calling them as the database owner.
-- MATCHES: sql/rpc/fn_reconcile_find.sql; sql/rpc/fn_reconcile_fix.sql; sql/rpc/make_monthly_snapshots.sql;
--          sql/rpc/cleanup_request_keys.sql; sql/rpc/cleanup_login_attempts.sql; sql/INDEX.md; sql/RULES.md

DROP FUNCTION IF EXISTS public.fn_business_has_records(bigint);
DROP FUNCTION IF EXISTS public.fn_jsonb_trim_scale(jsonb);
DROP FUNCTION IF EXISTS public.fn_sync_checksum(text, bigint, text[]);

REVOKE EXECUTE ON FUNCTION
  public.fn_reconcile_find(bigint, text),
  public.fn_reconcile_fix(bigint, text, bigint),
  public.make_monthly_snapshots(bigint),
  public.cleanup_request_keys(),
  public.cleanup_login_attempts()
  FROM fasolya_local_server;
