-- 0172_move_to_cloud_shop_pc_side
--
-- RUNS ON: local
-- WHAT:    The shop PC's side of the move back to the cloud (SYNC BARRIER): sync_barrier_lock (steps 1-2: lock once at most
--          100 changes wait, no photo waits and the Log is here; not after 2 timeouts within the hour, nor after a refusal
--          until the owner asks again), sync_barrier_progress (steps 3 and 5: progress, the 5-minute timeout), sync_barrier_compare
--          (step 4a), sync_barrier_requeue (step 4b: a table that differs is sent again once) and sync_barrier_end (the end:
--          moved for good, or refused with SYNC_CHECKSUM_MISMATCH).
-- WHY:     A hybrid business had no way back to the cloud: the owner's request reached nothing on the shop PC. Example: Riva
--          stops using her shop PC; her last 40 changes are sent, both copies are compared, and only then does the cloud
--          take over, so not one bill is lost.
-- MATCHES: sql/rpc/sync_barrier_lock.sql, sql/rpc/sync_barrier_progress.sql, sql/rpc/sync_barrier_compare.sql,
--          sql/rpc/sync_barrier_requeue.sql, sql/rpc/sync_barrier_end.sql; sql/RULES.md SYNC BARRIER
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
  SELECT pg_catalog.count(*)::integer INTO v_n FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed';
  IF COALESCE(p_working, false) OR v_n < COALESCE(s.lockdown_last_progress_count, v_n + 1) THEN
    UPDATE public.business_sync SET lockdown_last_progress_at = pg_catalog.now(), lockdown_last_progress_count = v_n,
           updated_at = pg_catalog.now() WHERE id_business = p_id_business;
  ELSIF s.lockdown_last_progress_at < pg_catalog.now() - interval '5 minutes' THEN
    -- step 5: unlock, count it, tell the developer; the request stays
    UPDATE public.business_sync SET is_lockdown_mode = false, lockdown_started_at = NULL, lockdown_pending_at_start = NULL,
           lockdown_last_progress_at = NULL, lockdown_last_progress_count = NULL,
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

CREATE FUNCTION public.sync_barrier_compare(p_id_business bigint, p_cloud jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_tables jsonb := public.fn_sync_compare_columns(true); v_bad text[] := '{}'; t text;
BEGIN
  IF NOT COALESCE((SELECT is_lockdown_mode FROM public.business_sync WHERE id_business = p_id_business), false)
     OR EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed') THEN
    PERFORM public.fn_raise('SYNC_NOT_LOCKED', 'compare only while locked with nothing waiting', 'business_sync', p_id_business);
  END IF;
  IF pg_catalog.jsonb_typeof(p_cloud) IS DISTINCT FROM 'object'
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_object_keys(v_tables) k WHERE pg_catalog.jsonb_typeof(p_cloud -> k) IS DISTINCT FROM 'string') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the cloud''s checksum of every table of the list', 'business_sync', p_id_business);
  END IF;
  FOR t IN SELECT pg_catalog.jsonb_object_keys(v_tables) ORDER BY 1 LOOP
    IF public.fn_sync_checksum(t, p_id_business, ARRAY(SELECT pg_catalog.jsonb_array_elements_text(v_tables -> t))) IS DISTINCT FROM p_cloud ->> t THEN
      v_bad := v_bad || t;
    END IF;
  END LOOP;
  RETURN pg_catalog.jsonb_build_object('mismatches', pg_catalog.to_jsonb(v_bad));
END
$$;
ALTER FUNCTION public.sync_barrier_compare(bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_compare(bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_compare(bigint, jsonb) TO fasolya_local_server;

CREATE FUNCTION public.sync_barrier_requeue(p_id_business bigint, p_table text)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pk text; v_n integer;
BEGIN
  IF NOT COALESCE((SELECT is_lockdown_mode FROM public.business_sync WHERE id_business = p_id_business), false) THEN
    PERFORM public.fn_raise('SYNC_NOT_LOCKED', 'repair only while locked', 'business_sync', p_id_business);
  END IF;
  IF p_table IS NULL OR NOT public.fn_sync_compare_columns(true) ? p_table THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a synced table', NULL, NULL);
  END IF;
  SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY k.ord) INTO v_pk
    FROM pg_catalog.pg_index i CROSS JOIN LATERAL pg_catalog.unnest(i.indkey) WITH ORDINALITY k(attnum, ord)
    JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
   WHERE i.indrelid = pg_catalog.format('public.%I', p_table)::regclass AND i.indisprimary;
  EXECUTE pg_catalog.format('INSERT INTO public.sync_queue (id_business, table_name, record_id, op, payload, next_attempt_at)
      SELECT $1, %L, (pg_catalog.to_jsonb(t) ->> ''id'')::bigint, ''upsert'', pg_catalog.to_jsonb(t), pg_catalog.now()
        FROM (SELECT * FROM public.%I WHERE id_business = $1 ORDER BY %s) t', p_table, p_table, v_pk) USING p_id_business;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.sync_barrier_requeue(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_requeue(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_requeue(bigint, text) TO fasolya_local_server;

CREATE FUNCTION public.sync_barrier_end(p_id_business bigint, p_moved boolean, p_tables text[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business FOR UPDATE;
  IF NOT FOUND OR NOT s.is_lockdown_mode THEN
    PERFORM public.fn_raise('SYNC_NOT_LOCKED', 'the business is not in the move to the cloud', 'business_sync', p_id_business);
  END IF;
  IF p_moved THEN
    UPDATE public.business SET sync_type = 'cloud' WHERE id = p_id_business;
    UPDATE public.business_sync SET switch_requested_to = NULL, consecutive_failed_lockdowns = 0, updated_at = pg_catalog.now()
     WHERE id_business = p_id_business;
    RETURN pg_catalog.jsonb_build_object('state', 'moved');
  END IF;
  IF COALESCE(pg_catalog.cardinality(p_tables), 0) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the tables that differ', 'business_sync', p_id_business);
  END IF;
  UPDATE public.business_sync SET is_lockdown_mode = false, lockdown_started_at = NULL, lockdown_pending_at_start = NULL,
         lockdown_last_progress_at = NULL, lockdown_last_progress_count = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business;
  PERFORM public.log_system_error(p_id_business, 'sync', 'SYNC_CHECKSUM_MISMATCH',
    pg_catalog.format('the move to the cloud was refused: %s still differ after one repair', pg_catalog.array_to_string(p_tables, ', ')),
    pg_catalog.jsonb_build_object('tables', pg_catalog.to_jsonb(p_tables), 'switch', true), 'critical');
  RETURN pg_catalog.jsonb_build_object('state', 'refused');
END
$$;
ALTER FUNCTION public.sync_barrier_end(bigint, boolean, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_end(bigint, boolean, text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_end(bigint, boolean, text[]) TO fasolya_local_server;

