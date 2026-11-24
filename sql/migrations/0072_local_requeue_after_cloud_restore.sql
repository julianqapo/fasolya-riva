-- 0072_local_requeue_after_cloud_restore
--
-- RUNS ON: local
-- WHAT:    New requeue_after_cloud_restore(business, the cloud's position): sets this server's 'completed' queue rows
--          above the cloud's position back to 'pending', so the worker sends them again in order; refuses with
--          SYNC_RESTORE_TOO_OLD when the cloud is behind rows the cleanup already deleted. cleanup_sync_queue now deletes
--          per business under the business lock and records the highest id it deleted (last_cleaned_queue_id).
-- WHY:     SYNC POSITION RULE. Example: the cloud is restored to 18:00 and says 3,200; Riva's PC sent up to 5,000, so
--          rows 3,201-5,000 are sent again and her evening is back on the cloud. If the cloud were restored 40 days back,
--          the rows from then are gone here: sending only the later ones would leave a hole nobody sees, so it refuses
--          and the stale-queue alert tells a person.
-- MATCHES: sql/rpc/requeue_after_cloud_restore.sql, sql/rpc/cleanup_sync_queue.sql, sql/RULES.md SYNC POSITION RULE

-- rpc/requeue_after_cloud_restore.sql
CREATE FUNCTION public.requeue_after_cloud_restore(p_id_business bigint, p_cloud_last bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_cleaned bigint; v_n integer;
BEGIN
  IF p_cloud_last IS NULL OR p_cloud_last < 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the cloud''s position is a queue id of 0 or more', 'business_sync', p_id_business);
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT last_cleaned_queue_id INTO v_cleaned FROM public.business_sync WHERE id_business = p_id_business FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such business on this server', 'business_sync', p_id_business); END IF;
  -- the rows after the cloud's position must all still be here; a deleted one would leave a hole on the cloud forever
  IF p_cloud_last < COALESCE(v_cleaned, 0) THEN
    PERFORM public.fn_raise('SYNC_RESTORE_TOO_OLD', pg_catalog.format(
      'the cloud is back at queue row %s, but rows up to %s were already deleted here: a person must look', p_cloud_last, v_cleaned),
      'business_sync', p_id_business);
  END IF;
  UPDATE public.sync_queue SET status = 'pending', attempts = 0, last_error = NULL, completed_at = NULL,
         next_attempt_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND status = 'completed' AND id > p_cloud_last;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n > 0 THEN   -- the cloud lost rows: worth knowing, though it repairs itself
    PERFORM public.log_system_error(p_id_business, 'sync', 'SYNC_RESENT', 'the cloud no longer had rows this server sent; they are sent again',
      pg_catalog.jsonb_build_object('cloud_last_applied', p_cloud_last, 'rows_sent_again', v_n), 'warning');
  END IF;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.requeue_after_cloud_restore(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.requeue_after_cloud_restore(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.requeue_after_cloud_restore(bigint, bigint) TO fasolya_local_server;

-- rpc/cleanup_sync_queue.sql
CREATE OR REPLACE FUNCTION public.cleanup_sync_queue()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE b bigint; v_n integer := 0; v_top bigint; v_count integer;
BEGIN
  FOR b IN SELECT DISTINCT id_business FROM public.sync_queue WHERE status = 'completed' AND completed_at < pg_catalog.now() - interval '30 days'
            ORDER BY 1 LOOP
    PERFORM pg_catalog.pg_advisory_xact_lock(b);
    PERFORM 1 FROM public.business_sync WHERE id_business = b FOR UPDATE;
    WITH d AS (DELETE FROM public.sync_queue WHERE id_business = b AND status = 'completed'
                AND completed_at < pg_catalog.now() - interval '30 days' RETURNING id)
    SELECT pg_catalog.max(id), pg_catalog.count(*) INTO v_top, v_count FROM d;
    -- SYNC POSITION RULE: these rows can no longer be sent again after a cloud restore
    UPDATE public.business_sync SET last_cleaned_queue_id = GREATEST(last_cleaned_queue_id, v_top), updated_at = pg_catalog.now()
     WHERE id_business = b;
    v_n := v_n + v_count;
  END LOOP;
  RETURN v_n;
END
$$;
