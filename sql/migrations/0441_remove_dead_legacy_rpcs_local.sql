-- 0441_remove_dead_legacy_rpcs_local
--
-- RUNS ON: local
-- WHAT:    Updates sync_barrier_progress to drop the unused 'tables' field (fn_sync_compare_columns call),
--          and drops the seven dead local-only legacy functions: remove_app_line_after_cancel,
--          list_removed_app_order_lines, start_sync_comparison, finish_sync_comparison,
--          sync_barrier_compare, sync_barrier_requeue, and fn_sync_compare_columns.
-- WHY:     None of these functions have any runtime caller in HEAD or any released version (v1.0.0–v1.0.4):
--          cloud-first approval (2026-12-07) retired remove_app_line_after_cancel and list_removed_app_order_lines,
--          and the daily/barrier row-count comparison was retired on 2026-12-19 (owner, 2026-12-27; REMOVE UNUSED LEGACY CODE).
-- SAFE:    sync_barrier_progress keeps its exact signature and all fields read by shop-pc/server/src/cloud/sync.ts
--          (state, pending, total); drops only dead local-only functions.
-- MATCHES: sql/rpc/sync_barrier_progress.sql; sql/rpc/list_unsent_changes.sql; sql/tables/business_sync.sql;
--          sql/tables/sync_queue.sql; sql/tables/system_error_log.sql; sql/tables/customer_order_tracking.sql;
--          sql/tables/order_status.sql; sql/INDEX.md; sql/RULES.md

-- sql/rpc/sync_barrier_progress.sql
CREATE OR REPLACE FUNCTION public.sync_barrier_progress(p_id_business bigint, p_working boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE; v_n integer;
BEGIN
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such business on this server', 'business_sync', p_id_business); END IF;
  IF NOT s.is_lockdown_mode THEN RETURN pg_catalog.jsonb_build_object('state', 'unlocked'); END IF;
  -- backward clock correction (0406): a progress timestamp left in the future must not stall the 5-minute auto-unlock
  IF s.lockdown_last_progress_at > pg_catalog.now() THEN
    UPDATE public.business_sync SET lockdown_last_progress_at = pg_catalog.now(), updated_at = pg_catalog.now()
     WHERE id_business = p_id_business;
    s.lockdown_last_progress_at := pg_catalog.now();
  END IF;
  SELECT pg_catalog.count(*)::integer INTO v_n FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed';
  IF COALESCE(p_working, false) OR v_n < COALESCE(s.lockdown_last_progress_count, v_n + 1) THEN
    UPDATE public.business_sync SET lockdown_last_progress_at = pg_catalog.now(), lockdown_last_progress_count = v_n,
           updated_at = pg_catalog.now() WHERE id_business = p_id_business;
  ELSIF s.lockdown_last_progress_at < pg_catalog.now() - interval '5 minutes' THEN
    -- step 5: unlock, count it, tell the developer; the request stays
    UPDATE public.business_sync SET is_lockdown_mode = false, lockdown_started_at = NULL, lockdown_pending_at_start = NULL,
           lockdown_last_progress_at = NULL, lockdown_last_progress_count = NULL, lockdown_repaired_at = NULL,
           consecutive_failed_lockdowns = consecutive_failed_lockdowns + 1, last_lockdown_failure_at = pg_catalog.now(),
           last_lockdown_failure_pending = v_n, updated_at = pg_catalog.now()
     WHERE id_business = p_id_business;
    PERFORM public.log_system_error(p_id_business, 'sync', 'SYNC_BARRIER_TIMEOUT',
      pg_catalog.format('the move to the cloud made no progress for 5 minutes with %s changes waiting; unlocked, tried again later', v_n),
      pg_catalog.jsonb_build_object('pending', v_n, 'failures', s.consecutive_failed_lockdowns + 1), 'warning');
    RETURN pg_catalog.jsonb_build_object('state', 'timeout', 'pending', v_n);
  END IF;
  RETURN pg_catalog.jsonb_build_object('state', CASE WHEN v_n = 0 THEN 'drained' ELSE 'draining' END, 'pending', v_n,
    'total', s.lockdown_pending_at_start);
END
$$;
ALTER FUNCTION public.sync_barrier_progress(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_progress(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_progress(bigint, boolean) TO fasolya_local_server;

DROP FUNCTION IF EXISTS public.remove_app_line_after_cancel(bigint, bigint);
DROP FUNCTION IF EXISTS public.list_removed_app_order_lines(bigint);
DROP FUNCTION IF EXISTS public.start_sync_comparison(bigint);
DROP FUNCTION IF EXISTS public.finish_sync_comparison(bigint, bigint, jsonb);
DROP FUNCTION IF EXISTS public.sync_barrier_compare(bigint, jsonb);
DROP FUNCTION IF EXISTS public.sync_barrier_requeue(bigint, text, boolean);
DROP FUNCTION IF EXISTS public.fn_sync_compare_columns(boolean);
