-- requeue_after_cloud_restore(p_id_business bigint, p_cloud_last bigint) RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC POSITION RULE: after the cloud was restored to an earlier time, it no longer has some rows this server
--            already sent and marked 'completed'. Given the cloud's position (get_sync_position), every 'completed' queue
--            row with a higher id is set back to 'pending', so the sync worker sends it again, in queue order. Normally the
--            cloud is not behind and nothing changes. If the cloud is behind rows the cleanup already deleted (kept 30 days),
--            they cannot be sent again: it refuses, so no later row is sent over the gap.
-- INPUTS:    the business (the job's own); the cloud's last applied queue id, as get_sync_position returned it
-- OUTPUT:    how many rows were set back to 'pending'
-- TABLES:    business_sync (read), sync_queue (update), system_error_log (insert, through log_system_error)
-- LOCKS:     the business lock, then the business_sync row FOR UPDATE (cleanup_sync_queue writes last_cleaned_queue_id
--            under the same lock), then the queue rows by the update
-- CHECKS:    a position (INVALID_VALUE: NULL or below 0); not behind the deleted rows (SYNC_RESTORE_TOO_OLD)
-- CALLED BY: the local server's sync worker, before every batch and at the daily check, holding the sync worker lock (so
--            no row is 'in_progress')
-- ACCESS:    internal, never granted to logins. SECURITY DEFINER, SET search_path = ''. Granted to fasolya_local_server.
-- ERRORS:    INVALID_VALUE, SYNC_RESTORE_TOO_OLD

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
