-- 0330_requeue_never_holds_up_orders
--
-- RUNS ON: local
-- WHAT:    requeue_after_cloud_restore first looks, with no lock, whether any sent queue row is after the cloud's position (and
--          the cloud not back before the deleted rows); normally there is none and it ends there. It and cleanup_sync_queue
--          no longer take the business lock: they share only the business_sync row lock, which is all they need with each
--          other. A new index, sync_queue_completed_after_idx (id_business, id) for sent rows, makes the look read only the
--          rows after the position.
-- WHY:     It runs before every batch, and it took the lock every order and payment takes, then read every sent row of 30
--          days while holding it. After a long outage, with thousands of rows to send, waiters' orders paused before every
--          batch; the hourly cleanup held the same lock while it deleted a month of rows. Example: Riva's internet comes back
--          after 3 hours with 6,000 rows to send: 30 batches, 30 pauses of every waiter's Send.
-- SAFE:    Same inputs and output, same checks and refusals. Only the sync worker marks rows sent and the cleanup deletes only
--          sent rows, so the look without a lock cannot miss a row. The index is built before the server starts (SCHEMA
--          DEPLOYMENT RULE).
-- MATCHES: sql/rpc/requeue_after_cloud_restore.sql, sql/rpc/cleanup_sync_queue.sql, sql/tables/sync_queue.sql;
--          sql/RULES.md SYNC POSITION RULE point 2
-- TESTS:   sql_test/70_sync.sql (neither takes the business lock: run while another session holds it; the index; the
--          requeue and its refusals as before); sql_test/attack/17_sync_lock_guard.sql (the same, on the catalog)

CREATE INDEX sync_queue_completed_after_idx ON public.sync_queue (id_business, id) WHERE status = 'completed';

-- rpc/requeue_after_cloud_restore.sql
CREATE OR REPLACE FUNCTION public.requeue_after_cloud_restore(p_id_business bigint, p_cloud_last bigint)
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
  -- the quick look, with no lock: nothing sent after the cloud's position, and the cloud not back before the deleted rows
  IF NOT EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status = 'completed' AND id > p_cloud_last)
     AND EXISTS (SELECT 1 FROM public.business_sync WHERE id_business = p_id_business
                  AND p_cloud_last >= COALESCE(last_cleaned_queue_id, 0)) THEN
    RETURN 0;
  END IF;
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
ALTER FUNCTION public.cleanup_sync_queue() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cleanup_sync_queue() FROM PUBLIC;
