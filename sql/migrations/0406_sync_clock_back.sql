-- 0406_sync_clock_back
--
-- RUNS ON: local
-- WHAT:    next_sync_batch, check_stale_sync_queue, sync_barrier_progress and sync_barrier_lock pull impossible future
--          timestamps back to now() when the shop PC's clock jumped backward (e.g. w32tm /resync after booting with a fast clock).
--          No table, input or grant changes.
-- WHY:     A shop PC that booted ahead of real time saved sync_queue.next_attempt_at and created_at (and business_sync's
--          lockdown_last_progress_at / last_lockdown_failure_at) in the future. When Windows corrected the clock back to real time,
--          next_sync_batch saw next_attempt_at > now() and stopped sending changes until real time caught up (hours or days, even
--          after restarts), check_stale_sync_queue computed negative wait minutes so SYNC_STUCK_ROWS never fired, and SYNC BARRIER
--          could not auto-unlock after 5 minutes or exit its 1-hour cooldown (review, 2026-12-23).
-- SAFE:    Replaces four local-only functions with the same signatures and grants. Normal retry waits (attempts > 0 within 5 minutes)
--          and normal lockdown / cooldown times in the past are untouched.
-- MATCHES: sql/rpc/next_sync_batch.sql, sql/rpc/check_stale_sync_queue.sql, sql/rpc/sync_barrier_progress.sql, sql/rpc/sync_barrier_lock.sql

-- rpc/next_sync_batch.sql
CREATE OR REPLACE FUNCTION public.next_sync_batch(p_id_business bigint, p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_rows jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a batch is 1 to 200 rows', NULL, NULL); END IF;
  UPDATE public.sync_queue SET status = 'pending', updated_at = pg_catalog.now() WHERE id_business = p_id_business AND status = 'in_progress';
  -- backward clock correction (0406): a new row (attempts = 0) never waits in the future, a retried row waits at most 5 minutes
  -- (fail_sync_row's cap), and created_at is never in the future; clamp impossible future times back to now()
  UPDATE public.sync_queue
     SET next_attempt_at = CASE WHEN (attempts = 0 AND next_attempt_at > pg_catalog.now())
                                  OR next_attempt_at > pg_catalog.now() + interval '5 minutes'
                                THEN pg_catalog.now() ELSE next_attempt_at END,
         created_at = LEAST(created_at, pg_catalog.now()),
         updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND status = 'pending'
     AND ((attempts = 0 AND next_attempt_at > pg_catalog.now())
          OR next_attempt_at > pg_catalog.now() + interval '5 minutes'
          OR created_at > pg_catalog.now());
  WITH due AS (
    SELECT q.id FROM public.sync_queue q
     WHERE q.id_business = p_id_business AND q.status = 'pending'
       -- ORDER: the oldest unfinished row decides; if it waits for its retry, the whole queue waits
       AND (SELECT o.next_attempt_at FROM public.sync_queue o WHERE o.id_business = p_id_business AND o.status = 'pending'
             ORDER BY o.id LIMIT 1) <= pg_catalog.now()
     ORDER BY q.id LIMIT p_limit FOR UPDATE),
  taken AS (
    UPDATE public.sync_queue q SET status = 'in_progress', last_attempt_at = pg_catalog.now(), updated_at = pg_catalog.now()
      FROM due WHERE q.id = due.id RETURNING q.id, q.table_name, q.op, q.payload)
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('queue_id', id, 'table_name', table_name, 'op', op, 'payload', payload)
           ORDER BY id), '[]'::jsonb) INTO v_rows FROM taken;
  RETURN v_rows;
END
$$;
ALTER FUNCTION public.next_sync_batch(bigint, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.next_sync_batch(bigint, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.next_sync_batch(bigint, integer) TO fasolya_local_server;

-- rpc/check_stale_sync_queue.sql
CREATE OR REPLACE FUNCTION public.check_stale_sync_queue(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE q public.sync_queue%ROWTYPE; v_minutes integer; v_severity public.error_severity; v_logged boolean := false;
BEGIN
  SELECT * INTO q FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed' ORDER BY id LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- backward clock correction (0406): a row saved while the clock was ahead must not hide from SYNC_STUCK_ROWS while offline
  IF q.created_at > pg_catalog.now() OR (q.attempts = 0 AND q.updated_at > pg_catalog.now()) THEN
    UPDATE public.sync_queue
       SET created_at = LEAST(created_at, pg_catalog.now()),
           updated_at = LEAST(updated_at, pg_catalog.now())
     WHERE id = q.id;
    q.created_at := LEAST(q.created_at, pg_catalog.now());
    q.updated_at := LEAST(q.updated_at, pg_catalog.now());
  END IF;
  v_minutes := (pg_catalog.date_part('epoch', pg_catalog.now() - CASE WHEN q.attempts = 0 THEN GREATEST(q.created_at, q.updated_at)
                                                                     ELSE q.created_at END) / 60)::integer;
  IF v_minutes < 30 THEN RETURN NULL; END IF;
  v_severity := CASE WHEN v_minutes >= 60 THEN 'critical' ELSE 'warning' END;
  IF NOT EXISTS (SELECT 1 FROM public.system_error_log WHERE id_business = p_id_business AND origin = 'local'
                    AND error_code = 'SYNC_STUCK_ROWS' AND table_name = 'sync_queue' AND record_id = q.id AND severity = v_severity) THEN
    PERFORM public.log_system_error(p_id_business, 'sync', 'SYNC_STUCK_ROWS',
      pg_catalog.format('change %s (%s %s) has not reached the cloud for %s minutes', q.id, q.table_name, q.record_id, v_minutes),
      pg_catalog.jsonb_build_object('queue_id', q.id, 'table_name', q.table_name, 'record_id', q.record_id, 'attempts', q.attempts,
        'last_error', q.last_error, 'minutes', v_minutes), v_severity, 'sync_queue', q.id);
    v_logged := true;
  END IF;
  RETURN pg_catalog.jsonb_build_object('queue_id', q.id, 'severity', v_severity, 'minutes', v_minutes, 'logged', v_logged);
END
$$;
ALTER FUNCTION public.check_stale_sync_queue(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.check_stale_sync_queue(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_stale_sync_queue(bigint) TO fasolya_local_server;

-- rpc/sync_barrier_progress.sql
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
    'total', s.lockdown_pending_at_start,
    'tables', CASE WHEN v_n = 0 THEN public.fn_sync_compare_columns(true) END);
END
$$;
ALTER FUNCTION public.sync_barrier_progress(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_progress(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_progress(bigint, boolean) TO fasolya_local_server;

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
  -- backward clock correction (0406): a cooldown timestamp left in the future must not hold COOLDOWN past 1 hour
  IF s.last_lockdown_failure_at > pg_catalog.now() THEN
    UPDATE public.business_sync SET last_lockdown_failure_at = pg_catalog.now(), updated_at = pg_catalog.now()
     WHERE id_business = p_id_business;
    s.last_lockdown_failure_at := pg_catalog.now();
  END IF;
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
                   -- the refusal names its request (0326): the same value, never two clocks compared; a refusal from before
                   -- 0326 names none and is still read by its time
                   AND CASE WHEN error_details ? 'switch_requested_at'
                            THEN error_details -> 'switch_requested_at' = pg_catalog.to_jsonb(EXTRACT(EPOCH FROM p_requested_at))
                            ELSE created_at >= COALESCE(p_requested_at, '-infinity') END) THEN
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
