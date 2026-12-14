-- 0334_move_repair_survives_restart
--
-- RUNS ON: local
-- WHAT:    sync_barrier_requeue takes p_last (default false): the worker's last table of the move's repair also marks it done
--          (business_sync.lockdown_repaired_at); sync_barrier_compare answers "repaired" when that mark belongs to this lock;
--          sync_barrier_end and sync_barrier_progress clear it whenever they unlock.
-- WHY:     The mark lived only in the worker's memory, so a PC restarted in the middle of a failing move repaired every differing
--          table again before refusing, the restaurant locked meanwhile (the audit's 14, owner 2026-12-14: "be careful, and reset
--          it"). It never refuses a move without its own repair: a mark from an earlier lock never counts, and every unlock
--          clears it.
-- SAFE:    The old 2-input sync_barrier_requeue is replaced by the 3-input one with a default, so a shop PC program one version
--          back, which sends 2, still works (and repairs as before). compare's answer only gains a key.
-- MATCHES: sql/rpc/sync_barrier_requeue.sql, sync_barrier_compare.sql, sync_barrier_end.sql, sync_barrier_progress.sql
-- TESTS:   sql_test/70_sync.sql; sql_test/attack/47_move_to_cloud.sql (signatures)

DROP FUNCTION public.sync_barrier_requeue(bigint, text);

-- rpc/sync_barrier_requeue.sql
CREATE OR REPLACE FUNCTION public.sync_barrier_requeue(p_id_business bigint, p_table text, p_last boolean DEFAULT false)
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
  IF COALESCE(p_last, false) THEN
    UPDATE public.business_sync SET lockdown_repaired_at = pg_catalog.now(), updated_at = pg_catalog.now() WHERE id_business = p_id_business;
  END IF;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.sync_barrier_requeue(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_requeue(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_requeue(bigint, text, boolean) TO fasolya_local_server;

-- rpc/sync_barrier_compare.sql
CREATE OR REPLACE FUNCTION public.sync_barrier_compare(p_id_business bigint, p_cloud jsonb)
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
  -- parents first: each table after the longest chain of synced tables it points to (a table's own parent, such as a
  -- reservation_order's parent_order_id, is not counted: sync_barrier_requeue sends a table's rows in primary key order)
  RETURN pg_catalog.jsonb_build_object('mismatches', COALESCE((
    WITH RECURSIVE edge AS (
      SELECT DISTINCT ch.relname::text COLLATE pg_catalog."default" AS child, pa.relname::text COLLATE pg_catalog."default" AS parent
        FROM pg_catalog.pg_constraint k
        JOIN pg_catalog.pg_class ch ON ch.oid = k.conrelid
        JOIN pg_catalog.pg_class pa ON pa.oid = k.confrelid
       WHERE k.contype = 'f' AND k.conrelid <> k.confrelid
         AND ch.relnamespace = 'public'::pg_catalog.regnamespace AND pa.relnamespace = 'public'::pg_catalog.regnamespace
         AND v_tables ? ch.relname::text AND v_tables ? pa.relname::text),
    chain (tbl, depth, path) AS (
      SELECT b, 0, ARRAY[b] FROM pg_catalog.unnest(v_bad) b
      UNION ALL
      SELECT c.tbl, c.depth + 1, c.path || e.parent
        FROM chain c JOIN edge e ON e.child = c.path[pg_catalog.array_length(c.path, 1)]
       WHERE e.parent <> ALL (c.path))   -- never round a loop of foreign keys (none today: guard M07)
    SELECT pg_catalog.jsonb_agg(x.tbl ORDER BY x.depth, x.tbl)
      FROM (SELECT tbl, pg_catalog.max(depth) AS depth FROM chain GROUP BY tbl) x), '[]'::jsonb),
    'repaired', COALESCE((SELECT lockdown_repaired_at >= lockdown_started_at FROM public.business_sync WHERE id_business = p_id_business), false));
END
$$;
ALTER FUNCTION public.sync_barrier_compare(bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_compare(bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_compare(bigint, jsonb) TO fasolya_local_server;

-- rpc/sync_barrier_end.sql
CREATE OR REPLACE FUNCTION public.sync_barrier_end(p_id_business bigint, p_moved boolean, p_tables text[], p_requested_at timestamptz DEFAULT NULL)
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
         lockdown_last_progress_at = NULL, lockdown_last_progress_count = NULL, lockdown_repaired_at = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business;
  PERFORM public.log_system_error(p_id_business, 'sync', 'SYNC_CHECKSUM_MISMATCH',
    pg_catalog.format('the move to the cloud was refused: %s still differ after one repair', pg_catalog.array_to_string(p_tables, ', ')),
    pg_catalog.jsonb_build_object('tables', pg_catalog.to_jsonb(p_tables), 'switch', true)
      || CASE WHEN p_requested_at IS NULL THEN '{}'::jsonb
              ELSE pg_catalog.jsonb_build_object('switch_requested_at', EXTRACT(EPOCH FROM p_requested_at)) END, 'critical');
  RETURN pg_catalog.jsonb_build_object('state', 'refused');
END
$$;
ALTER FUNCTION public.sync_barrier_end(bigint, boolean, text[], timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_end(bigint, boolean, text[], timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_end(bigint, boolean, text[], timestamptz) TO fasolya_local_server;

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

