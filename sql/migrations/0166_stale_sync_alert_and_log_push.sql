-- 0166_stale_sync_alert_and_log_push
--
-- RUNS ON: local
-- WHAT:    Three functions for the shop PC's program: check_stale_sync_queue (SYNC HEALTH RULE: the stale queue alert,
--          SYNC_STUCK_ROWS once at 30 minutes and once at 1 hour), next_system_errors and mark_system_errors_synced (SYSTEM
--          ERROR LOG SYNC RULE: the log worker sends the PC's error rows to the cloud through push_system_errors).
-- WHY:     A shop's change stuck in its queue was seen by nobody but the owner's card, and the shop PC's error log never
--          left the PC, so the developer could not see why without logging into it. Example: a waiter's edit is refused by
--          the cloud for an hour; the developer's cloud log now shows the row, its table and the cloud's error.
-- MATCHES: sql/rpc/check_stale_sync_queue.sql, sql/rpc/next_system_errors.sql, sql/rpc/mark_system_errors_synced.sql;
--          sql/RULES.md SYNC HEALTH RULE, SYSTEM ERROR LOG SYNC RULE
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

CREATE FUNCTION public.next_system_errors(p_id_business bigint, p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'from 1 to 200 rows', 'system_error_log', NULL);
  END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'counter', e.counter, 'table_name', e.table_name,
      'record_id', e.record_id, 'id_staff', e.id_staff, 'id_customer', e.id_customer, 'error_source', e.error_source,
      'error_code', e.error_code, 'error_message', e.error_message, 'error_details', e.error_details, 'severity', e.severity,
      'created_at', e.created_at) ORDER BY e.counter)
    FROM (SELECT * FROM public.system_error_log WHERE id_business = p_id_business AND origin = 'local' AND NOT is_synced
           ORDER BY counter LIMIT p_limit) e), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.next_system_errors(bigint, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.next_system_errors(bigint, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.next_system_errors(bigint, integer) TO fasolya_local_server;

CREATE FUNCTION public.mark_system_errors_synced(p_id_business bigint, p_ids bigint[])
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  UPDATE public.system_error_log SET is_synced = true
   WHERE id_business = p_id_business AND origin = 'local' AND id = ANY (COALESCE(p_ids, '{}')) AND NOT is_synced;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.mark_system_errors_synced(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_system_errors_synced(bigint, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_system_errors_synced(bigint, bigint[]) TO fasolya_local_server;
