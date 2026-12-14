-- cleanup_sync_queue() RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   Deletes 'completed' sync_queue rows older than 30 days (SYNC HEALTH RULE, cleanup; on the SOFT-DELETE RULE's list). The
--            queue's id keeps increasing and is never reused. Records the highest id it deleted in the business's
--            business_sync.last_cleaned_queue_id (SYNC POSITION RULE), so requeue_after_cloud_restore knows which rows can no
--            longer be sent again.
-- INPUTS:    none
-- OUTPUT:    how many rows were deleted
-- TABLES:    sync_queue (delete), business_sync (lock, update last_cleaned_queue_id)
-- LOCKS:     per business: its business_sync row FOR UPDATE (requeue_after_cloud_restore reads last_cleaned_queue_id and
--            sets rows back under the same row lock, so a row is never deleted while it is being sent again). Never the
--            business lock (0330): it deletes only sent queue rows, which no order touches. Why: every hour it held the lock
--            every order and payment takes while it deleted a month of rows.
-- CHECKS:    only 'completed' rows
-- CALLED BY: the local server's hourly job (shop-pc/server/src/database/hourly.ts)
-- ACCESS:    internal, never granted. SET search_path = ''. Granted to fasolya_local_server.
-- ERRORS:    none

CREATE FUNCTION public.cleanup_sync_queue()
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
GRANT EXECUTE ON FUNCTION public.cleanup_sync_queue() TO fasolya_local_server;   -- given by 0029; the hourly job (hourly.ts) runs it
