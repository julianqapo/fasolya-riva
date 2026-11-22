-- cleanup_sync_queue() RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   Deletes 'completed' sync_queue rows older than 30 days (SYNC HEALTH RULE, cleanup; on the SOFT-DELETE RULE's list). The
--            queue's id keeps increasing and is never reused.
-- INPUTS:    none
-- OUTPUT:    how many rows were deleted
-- TABLES:    sync_queue (delete)
-- LOCKS:     none (rows already sent and never read again)
-- CHECKS:    only 'completed' rows
-- CALLED BY: the local server's daily job
-- ACCESS:    internal, never granted. SET search_path = ''. Granted to fasolya_local_server.
-- ERRORS:    none

CREATE FUNCTION public.cleanup_sync_queue()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  DELETE FROM public.sync_queue WHERE status = 'completed' AND completed_at < pg_catalog.now() - interval '30 days';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.cleanup_sync_queue() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cleanup_sync_queue() FROM PUBLIC;
