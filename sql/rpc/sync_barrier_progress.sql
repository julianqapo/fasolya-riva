-- sync_barrier_progress(p_id_business bigint, p_working boolean) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC BARRIER steps 3-5, while the business is locked: how many changes still wait; each time fewer wait, the
--            progress time moves (lockdown_last_progress_at); p_working moves it too (e.g. while finishing a cloud switch in
--            sync.ts), so an active finish step is not taken for a stall. No progress for 5 minutes: the lock is taken off (the
--            business is back to normal hybrid work, sync_type was never changed), consecutive_failed_lockdowns goes up and
--            SYNC_BARRIER_TIMEOUT is logged; the request stays and is tried again (sync_barrier_lock).
--            Nothing waiting: 'drained'.
-- INPUTS:    the business (the shop PC's own); whether the finish step is still working
-- OUTPUT:    {"state": "unlocked" | "timeout" | "draining" | "drained", "pending": n, "total": changes waiting when it locked}
-- TABLES:    business_sync (lock, update), sync_queue (read), system_error_log (written through log_system_error)
-- LOCKS:     the business_sync row FOR UPDATE
-- CHECKS:    none
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role, about every second while locked
--            (p_working false while draining, true while finishing once the cloud already moved to 'cloud')
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    NOT_FOUND

CREATE FUNCTION public.sync_barrier_progress(p_id_business bigint, p_working boolean)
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
