-- 0336_daily_check_while_log_copies
--
-- RUNS ON: local
-- WHAT:    start_sync_comparison runs the daily check again while the old Log rows are still being copied, without the Log
--          (as before 0331); finish_sync_comparison answers busy, never INVALID_VALUE, when the Log copy ended during the
--          check (the Log alone missing from the cloud's checksums while it is now on the list).
-- WHY:     0331 ran no check at all until the copy was done; a copy stuck for days (a PC that must be updated first) left the
--          business with no daily check (code review, owner 2026-12-14: "fix the first one"). The race 0331 was for is now
--          a quiet retry next hour.
-- SAFE:    Same inputs and outputs; only 'busy' more often, and only in that one case.
-- MATCHES: sql/rpc/start_sync_comparison.sql, sql/rpc/finish_sync_comparison.sql
-- TESTS:   sql_test/70_sync.sql (a check without the Log while it is copied; the copy ending during it: busy, nothing saved)

-- rpc/start_sync_comparison.sql
CREATE OR REPLACE FUNCTION public.start_sync_comparison(p_id_business bigint)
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

-- rpc/finish_sync_comparison.sql
CREATE OR REPLACE FUNCTION public.finish_sync_comparison(p_id_business bigint, p_queue_id bigint, p_cloud jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_tables jsonb; v_local jsonb := '{}'; v_bad text[] := '{}'; t text; v_sum text;
BEGIN
  v_tables := public.fn_sync_compare_columns(COALESCE((SELECT is_log_download_done FROM public.business_sync
                                                        WHERE id_business = p_id_business), false));
  IF pg_catalog.jsonb_typeof(p_cloud) = 'object' AND v_tables ? 'log' AND NOT p_cloud ? 'log'
     AND NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_object_keys(v_tables) k
                      WHERE k <> 'log' AND pg_catalog.jsonb_typeof(p_cloud -> k) IS DISTINCT FROM 'string') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'busy');   -- the Log copy ended during this check: next hour (0336)
  END IF;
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

