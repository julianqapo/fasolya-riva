-- 0331_no_daily_check_while_log_copies
--
-- RUNS ON: local
-- WHAT:    start_sync_comparison says the daily check is not due while the old Log rows are still being copied
--          (business_sync.is_log_download_done false); once they are all here it compares every synced table, the Log
--          included.
-- WHY:     The check left the Log out until its copy was done. When the copy finished in the middle of a check, the start had
--          left the Log out but the end (finish_sync_comparison) expected it, and logged a false critical INVALID_VALUE.
--          Example: Riva's new PC finishes its Log copy at 03:00:05, during the 03:00 check (owner, 2026-12-14: skip the check
--          until the copy is done, the simplest way).
-- SAFE:    Same inputs and output; it only says "not due" more often. The first check of a new PC comes once its Log is
--          copied, usually minutes to hours after it starts.
-- MATCHES: sql/rpc/start_sync_comparison.sql; sql/RULES.md SYNC HEALTH RULE, daily check
-- TESTS:   sql_test/70_sync.sql (no check while the Log is copied; the Log compared once it is here)

-- rpc/start_sync_comparison.sql
CREATE OR REPLACE FUNCTION public.start_sync_comparison(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE;
BEGIN
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business;
  IF NOT FOUND OR s.is_replaced OR s.is_lockdown_mode OR NOT s.is_log_download_done
     OR s.last_compared_day >= public.fn_business_today(p_id_business) THEN
    RETURN pg_catalog.jsonb_build_object('due', false);
  END IF;
  RETURN pg_catalog.jsonb_build_object('due', true,
    'quiet', NOT EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed'),
    'queue_id', COALESCE((SELECT pg_catalog.max(id) FROM public.sync_queue WHERE id_business = p_id_business), 0),
    'tables', public.fn_sync_compare_columns(true));
END
$$;
ALTER FUNCTION public.start_sync_comparison(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_sync_comparison(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_sync_comparison(bigint) TO fasolya_local_server;
