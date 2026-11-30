-- finish_sync_rows(p_id_business bigint, p_ids bigint[]) RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   After the cloud saved a batch (apply_sync_batch answered), its rows are done: 'completed'. Kept 30 days, then
--            the daily cleanup deletes them (SYNC HEALTH RULE).
-- INPUTS:    the business (the shop PC's own); the queue ids the cloud saved
-- OUTPUT:    how many rows were marked
-- TABLES:    sync_queue (update)
-- LOCKS:     the rows, by their one UPDATE (only 'in_progress' rows of this business)
-- CHECKS:    this business's rows that are in progress only (another business's or an unsent row is left as it is)
-- CALLED BY: the local server's sync worker, its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.finish_sync_rows(p_id_business bigint, p_ids bigint[])
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  UPDATE public.sync_queue SET status = 'completed', completed_at = pg_catalog.now(), last_error = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = ANY (COALESCE(p_ids, '{}')) AND status = 'in_progress';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.finish_sync_rows(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.finish_sync_rows(bigint, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finish_sync_rows(bigint, bigint[]) TO fasolya_local_server;
