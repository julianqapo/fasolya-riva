-- finish_sync_comparison(p_id_business bigint, p_queue_id bigint, p_cloud jsonb) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC HEALTH RULE, daily check, the end: computes this PC's checksum (its row count since 0240) of every table of the list
--            (fn_sync_compare_columns, the same list start_sync_comparison gave), then checks that nothing moved since the
--            start: still no change waiting and the newest queue id still p_queue_id. If anything moved, the result is
--            thrown away ('busy': the worker tries again in an hour), so an alert is only ever a real difference. Else
--            each table whose checksum differs from the cloud's writes one developer log row (system_error_log: source
--            'sync', code SYNC_CHECKSUM_MISMATCH, severity 'critical') with the table and both values, and the day is
--            marked done (business_sync.last_compared_day). The log worker sends the rows to the cloud.
--            Why the checks come after the count: a change saved during the count is in the same transaction as its queue
--            row, so if the count saw it, the check sees its queue row and throws the result away.
-- INPUTS:    the business (the shop PC's own); the newest queue id start_sync_comparison noted; the cloud's checksums
--            ({table name: checksum}, from get_sync_checksum), one for every table of the list
-- OUTPUT:    {"status": "busy"} or {"status": "compared", "tables": n, "mismatches": [table names]}
-- TABLES:    sync_queue (read), the synced tables (read, through fn_sync_checksum), business_sync (update:
--            last_compared_day), system_error_log (written through log_system_error)
-- LOCKS:     the business_sync row by its UPDATE; only the one sync worker calls it, holding the business's sync lock
-- CHECKS:    a checksum from the cloud for every table of the list (INVALID_VALUE: nothing is compared or saved). One case
--            apart (0336): the Log alone missing while it is now on the list means the old Log rows finished copying during
--            this check (the start left the Log out): 'busy', nothing saved, and the next hour compares it too. Why: it was
--            INVALID_VALUE, a false error for the developer. Example: Riva's new PC finishes its Log copy at 03:00:05, in
--            the middle of the 03:00 check.
-- CALLED BY: nothing since 2026-12-19 (owner; before, the shop PC's sync worker after the cloud's counts):
--            nothing is counted against the cloud, daily or before the move: an empty sync queue already says the cloud has
--            everything (sql/RULES.md: SYNC HEALTH RULE, SYNC BARRIER step 4). Kept because the schema only grows (CLAUDE.md
--            section 2, Database rules 1).
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    INVALID_VALUE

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
