-- 0169_daily_sync_comparison
--
-- RUNS ON: local
-- WHAT:    The shop PC's side of the daily comparison (SYNC HEALTH RULE): fn_sync_compare_columns (the tables and columns
--          compared), start_sync_comparison (is it due, is nothing in flight, what to compare) and finish_sync_comparison
--          (this PC's checksums, the check that nothing moved, SYNC_CHECKSUM_MISMATCH for each table that differs, the day
--          marked done).
-- WHY:     Each change is sent once; a row the cloud loses later (a restore older than 30 days, a bug) was never noticed.
--          Example: the cloud shows table 5's bill of three weeks ago still open; the developer's log now says the
--          reservation table differs, with both checksums, the next night.
-- MATCHES: sql/rpc/fn_sync_compare_columns.sql, sql/rpc/start_sync_comparison.sql, sql/rpc/finish_sync_comparison.sql;
--          sql/RULES.md SYNC HEALTH RULE
CREATE FUNCTION public.fn_sync_compare_columns(p_with_log boolean)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_object_agg(c.relname, (
           SELECT pg_catalog.jsonb_agg(a.attname ORDER BY a.attnum) FROM pg_catalog.pg_attribute a
            WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
              AND NOT (c.relname = 'product_img' AND a.attname = 'local_path'))), '{}'::jsonb)
    FROM pg_catalog.pg_class c
   WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND (p_with_log OR c.relname <> 'log')
     AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_mirror_guard')
$$;
ALTER FUNCTION public.fn_sync_compare_columns(boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sync_compare_columns(boolean) FROM PUBLIC;

CREATE FUNCTION public.start_sync_comparison(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE;
BEGIN
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business;
  IF NOT FOUND OR s.is_replaced OR s.is_lockdown_mode
     OR s.last_compared_day >= public.fn_business_today(p_id_business) THEN
    RETURN pg_catalog.jsonb_build_object('due', false);
  END IF;
  RETURN pg_catalog.jsonb_build_object('due', true,
    'quiet', NOT EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed'),
    'queue_id', COALESCE((SELECT pg_catalog.max(id) FROM public.sync_queue WHERE id_business = p_id_business), 0),
    'tables', public.fn_sync_compare_columns(s.is_log_download_done));
END
$$;
ALTER FUNCTION public.start_sync_comparison(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_sync_comparison(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_sync_comparison(bigint) TO fasolya_local_server;

CREATE FUNCTION public.finish_sync_comparison(p_id_business bigint, p_queue_id bigint, p_cloud jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_tables jsonb; v_local jsonb := '{}'; v_bad text[] := '{}'; t text; v_sum text;
BEGIN
  v_tables := public.fn_sync_compare_columns(COALESCE((SELECT is_log_download_done FROM public.business_sync
                                                        WHERE id_business = p_id_business), false));
  IF pg_catalog.jsonb_typeof(p_cloud) IS DISTINCT FROM 'object'
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_object_keys(v_tables) k
                 WHERE pg_catalog.jsonb_typeof(p_cloud -> k) IS DISTINCT FROM 'string') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the cloud''s checksum of every table of the list', 'business_sync', p_id_business);
  END IF;
  FOR t IN SELECT pg_catalog.jsonb_object_keys(v_tables) ORDER BY 1 LOOP
    v_sum := public.fn_sync_checksum(t, p_id_business, ARRAY(SELECT pg_catalog.jsonb_array_elements_text(v_tables -> t)));
    v_local := v_local || pg_catalog.jsonb_build_object(t, v_sum);
  END LOOP;
  -- nothing in flight, then or now (SYNC HEALTH RULE, "when it runs")
  IF EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed')
     OR COALESCE((SELECT pg_catalog.max(id) FROM public.sync_queue WHERE id_business = p_id_business), 0) IS DISTINCT FROM p_queue_id THEN
    RETURN pg_catalog.jsonb_build_object('status', 'busy');
  END IF;
  FOR t IN SELECT pg_catalog.jsonb_object_keys(v_tables) ORDER BY 1 LOOP
    CONTINUE WHEN v_local ->> t = p_cloud ->> t;
    v_bad := v_bad || t;
    PERFORM public.log_system_error(p_id_business, 'sync', 'SYNC_CHECKSUM_MISMATCH',
      pg_catalog.format('%s differs between the shop PC (%s) and the cloud (%s)', t, v_local ->> t, p_cloud ->> t),
      pg_catalog.jsonb_build_object('table_name', t, 'local', v_local ->> t, 'cloud', p_cloud ->> t), 'critical', t, NULL);
  END LOOP;
  UPDATE public.business_sync SET last_compared_day = public.fn_business_today(p_id_business), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business;
  RETURN pg_catalog.jsonb_build_object('status', 'compared', 'tables', (SELECT pg_catalog.count(*) FROM pg_catalog.jsonb_object_keys(v_tables)),
    'mismatches', pg_catalog.to_jsonb(v_bad));
END
$$;
ALTER FUNCTION public.finish_sync_comparison(bigint, bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.finish_sync_comparison(bigint, bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finish_sync_comparison(bigint, bigint, jsonb) TO fasolya_local_server;
