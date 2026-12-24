-- next_sync_batch(p_id_business bigint, p_limit integer) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   The sync worker's next batch (SYNC BATCH RULE): the business's oldest unfinished queue row and the rows right
--            after it, in queue order, up to p_limit (at most 200), marked 'in_progress'. Nothing when the queue is empty or
--            the oldest row waits for its retry time (ORDER: never skip ahead, a newer copy of a row must never reach the
--            cloud before an older one). Rows left 'in_progress' by a stopped worker go back to 'pending' first: only the one
--            worker, holding the business's sync lock, calls this (ONE WORKER).
-- INPUTS:    the business (the shop PC's own); how many rows at most
-- OUTPUT:    [{queue_id, table_name, op, payload}] in queue order, the shape apply_sync_batch takes
-- TABLES:    sync_queue (update, read)
-- LOCKS:     the business's unfinished queue rows FOR UPDATE, oldest first
-- CHECKS:    a limit from 1 to 200 (INVALID_VALUE)
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.next_sync_batch(p_id_business bigint, p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_rows jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a batch is 1 to 200 rows', NULL, NULL); END IF;
  UPDATE public.sync_queue SET status = 'pending', updated_at = pg_catalog.now() WHERE id_business = p_id_business AND status = 'in_progress';
  -- backward clock correction (0406): a new row (attempts = 0) never waits in the future, a retried row waits at most 5 minutes
  -- (fail_sync_row's cap), and created_at is never in the future; clamp impossible future times back to now()
  UPDATE public.sync_queue
     SET next_attempt_at = CASE WHEN (attempts = 0 AND next_attempt_at > pg_catalog.now())
                                  OR next_attempt_at > pg_catalog.now() + interval '5 minutes'
                                THEN pg_catalog.now() ELSE next_attempt_at END,
         created_at = LEAST(created_at, pg_catalog.now()),
         updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND status = 'pending'
     AND ((attempts = 0 AND next_attempt_at > pg_catalog.now())
          OR next_attempt_at > pg_catalog.now() + interval '5 minutes'
          OR created_at > pg_catalog.now());
  WITH due AS (
    SELECT q.id FROM public.sync_queue q
     WHERE q.id_business = p_id_business AND q.status = 'pending'
       -- ORDER: the oldest unfinished row decides; if it waits for its retry, the whole queue waits
       AND (SELECT o.next_attempt_at FROM public.sync_queue o WHERE o.id_business = p_id_business AND o.status = 'pending'
             ORDER BY o.id LIMIT 1) <= pg_catalog.now()
     ORDER BY q.id LIMIT p_limit FOR UPDATE),
  taken AS (
    UPDATE public.sync_queue q SET status = 'in_progress', last_attempt_at = pg_catalog.now(), updated_at = pg_catalog.now()
      FROM due WHERE q.id = due.id RETURNING q.id, q.table_name, q.op, q.payload)
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('queue_id', id, 'table_name', table_name, 'op', op, 'payload', payload)
           ORDER BY id), '[]'::jsonb) INTO v_rows FROM taken;
  RETURN v_rows;
END
$$;
ALTER FUNCTION public.next_sync_batch(bigint, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.next_sync_batch(bigint, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.next_sync_batch(bigint, integer) TO fasolya_local_server;
