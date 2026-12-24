-- check_stale_sync_queue(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC HEALTH RULE, stale queue alert: when the business's oldest unsent change has waited 30 minutes, write one
--            developer log row (system_error_log: source 'sync', code SYNC_STUCK_ROWS, severity 'warning'), and one more at
--            1 hour ('critical'), with the change's queue id, table, record id, tries and last error. The log worker sends
--            them to the cloud (SYSTEM ERROR LOG SYNC RULE), so the cause is seen without logging into the shop PC. Each
--            severity is written once per stuck change, so a change stuck for a day writes two rows, not one every 30
--            seconds. The owner learns it from the Shop PC card (get_local_server_status: STUCK, OUT_OF_TOUCH).
--            The wait counts from the change's creation; a change set back to waiting after a cloud restore (attempts 0,
--            requeue_after_cloud_restore) counts from that moment, so rows sent again raise no false alarm. A change the
--            cloud refused counts from its creation: refused, it really is stuck.
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    null when nothing has waited 30 minutes; else {"queue_id", "severity", "minutes", "logged": true when this call
--            wrote the row}
-- TABLES:    sync_queue (read, update), system_error_log (read; written through log_system_error)
-- LOCKS:     none: only the one sync worker calls it, holding the business's sync lock (ONE WORKER), so two calls never meet
-- CHECKS:    none: it reads, and writes only the developer's log
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role, about every 30 seconds
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.check_stale_sync_queue(p_id_business bigint)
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
