-- 0029_cleanup_sync_queue
--
-- RUNS ON: local
-- WHAT:    cleanup_sync_queue: the local server's daily job deletes 'completed' sync_queue rows older than 30 days.
-- WHY:     SYNC HEALTH RULE (cleanup); it was named in sync_queue.sql but never written (found by the reference check).
-- MATCHES: sql/rpc/cleanup_sync_queue.sql

-- rpc/cleanup_sync_queue.sql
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

GRANT EXECUTE ON FUNCTION public.cleanup_sync_queue() TO fasolya_local_server;
