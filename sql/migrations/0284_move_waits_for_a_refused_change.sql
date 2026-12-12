-- 0284_move_waits_for_a_refused_change
--
-- RUNS ON: local
-- WHAT:    sync_barrier_lock no longer locks the business for the move back to the cloud while the oldest change waiting was
--          refused by the cloud and is not sent yet (sync_queue.attempts > 0): it answers "waiting" with the reason REFUSED,
--          and locks as soon as that change goes.
-- WHY:     The lock looked only at how many changes wait (100 or fewer), not at whether the cloud takes them. When it does
--          not (no paid time left: SUBSCRIPTION_EXPIRED; or one change it refuses every time), nothing could leave, the lock
--          timed out after 5 minutes, and after two timeouts it came back every hour, forever. Example: Riva's paid time ended
--          on 1 December (business.subscribed_until) with 40 changes waiting (sync_queue.status 'pending'); she asked to move
--          back (business_sync.switch_requested_to 'cloud'), and every hour no waiter could send an order for 5 minutes.
-- SAFE:    Same inputs, same output shape, same locks; one more reason the move waits. No table changes; no row is touched.
-- MATCHES: sql/rpc/sync_barrier_lock.sql; sql/RULES.md SYNC BARRIER step 2
-- TESTS:   sql_test/70_sync.sql (the oldest change refused: waiting, REFUSED, nothing locked; sent: locked)

-- rpc/sync_barrier_lock.sql
CREATE OR REPLACE FUNCTION public.sync_barrier_lock(p_id_business bigint, p_requested_at timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE; v_n integer; v_reason text;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such business on this server', 'business_sync', p_id_business); END IF;
  SELECT pg_catalog.count(*)::integer INTO v_n FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed';
  IF (SELECT sync_type FROM public.business WHERE id = p_id_business) = 'cloud' THEN
    RETURN pg_catalog.jsonb_build_object('state', 'moved', 'pending', v_n);
  ELSIF s.is_replaced THEN
    RETURN pg_catalog.jsonb_build_object('state', 'replaced', 'pending', v_n);
  ELSIF s.is_lockdown_mode THEN
    RETURN pg_catalog.jsonb_build_object('state', 'locked', 'pending', v_n);
  -- step 4c: the copies differed at this request; only a new request from the owner starts again
  ELSIF EXISTS (SELECT 1 FROM public.system_error_log WHERE id_business = p_id_business AND origin = 'local'
                   AND error_code = 'SYNC_CHECKSUM_MISMATCH' AND error_details ->> 'switch' = 'true'
                   AND created_at >= COALESCE(p_requested_at, '-infinity')) THEN
    RETURN pg_catalog.jsonb_build_object('state', 'refused', 'pending', v_n);
  END IF;
  v_reason := CASE
    WHEN s.consecutive_failed_lockdowns >= 2 AND s.last_lockdown_failure_at > pg_catalog.now() - interval '1 hour' THEN 'COOLDOWN'
    WHEN NOT s.is_log_download_done THEN 'LOG'
    WHEN EXISTS (SELECT 1 FROM public.product_img WHERE id_business = p_id_business AND local_path IS NOT NULL AND NOT is_uploaded) THEN 'PHOTOS'
    -- the oldest change waiting was refused (unpaid, a row the cloud refuses, no internet): nothing behind it can go (0284)
    WHEN (SELECT attempts FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed' ORDER BY id LIMIT 1) > 0 THEN 'REFUSED'
    WHEN v_n > 100 THEN 'DRAINING' END;
  IF v_reason IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('state', 'waiting', 'reason', v_reason, 'pending', v_n);
  END IF;
  UPDATE public.business_sync SET is_lockdown_mode = true, switch_requested_to = 'cloud', lockdown_started_at = pg_catalog.now(),
         lockdown_pending_at_start = v_n, lockdown_last_progress_at = pg_catalog.now(), lockdown_last_progress_count = v_n,
         updated_at = pg_catalog.now()
   WHERE id_business = p_id_business;
  RETURN pg_catalog.jsonb_build_object('state', 'locked', 'pending', v_n);
END
$$;
ALTER FUNCTION public.sync_barrier_lock(bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_lock(bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_lock(bigint, timestamptz) TO fasolya_local_server;
