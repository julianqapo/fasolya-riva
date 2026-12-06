-- sync_barrier_lock(p_id_business bigint, p_requested_at timestamptz) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC BARRIER steps 1-2, the move back to the cloud: the shop PC's sync worker calls it while the owner's request
--            (the cloud's business_sync.switch_requested_to = 'cloud') is in place. It locks the business (is_lockdown_mode:
--            every write is refused, SYNC_LOCKDOWN) only once at most 100 changes wait to be sent, no product photo waits to
--            upload and the old Log rows are all here; until then the restaurant keeps working while the queue drains.
--            Not again within an hour after 2 timeouts in a row (step 5), and not again after the copies were found to
--            differ (step 4c) until the owner asks again (a later p_requested_at): a person must look first.
-- INPUTS:    the business (the shop PC's own); when the owner asked (the cloud's switch_requested_at)
-- OUTPUT:    {"state": "locked" | "moved" | "replaced" | "refused" | "waiting", "reason": DRAINING | PHOTOS | LOG | COOLDOWN
--            (waiting only), "pending": changes waiting}
-- TABLES:    business, business_sync (lock, update), sync_queue, product_img, system_error_log (read)
-- LOCKS:     the business lock (pg_advisory_xact_lock(id_business), the one every write takes first), then the business_sync row:
--            a write in progress finishes first, every later one sees the lock (LOCK BEFORE READ)
-- CHECKS:    none: it reads the state and decides
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    NOT_FOUND (no such business here)

CREATE FUNCTION public.sync_barrier_lock(p_id_business bigint, p_requested_at timestamptz)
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
