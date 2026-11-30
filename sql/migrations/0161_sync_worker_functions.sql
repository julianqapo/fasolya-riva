-- 0161_sync_worker_functions
--
-- RUNS ON: local
-- WHAT:    The sync worker's four functions on the shop PC: next_sync_batch (the next rows to send, in order),
--          finish_sync_rows (the cloud saved them), fail_sync_row (RETRY RULE), mark_server_replaced (ONE ACTIVE SERVER RULE
--          point 3).
-- WHY:     pending-issues.md, "The shop PC program's two missing ways in" (1): the sync worker reads its own queue rows to
--          send them, but its role reads no table and no function returned them, so nothing a hybrid shop did would ever
--          reach the cloud. Example: Riva works on her shop PC all day; her cloud dashboard and her customers' app still
--          show yesterday's menu and no bills.
-- MATCHES: sql/rpc/next_sync_batch.sql, sql/rpc/finish_sync_rows.sql, sql/rpc/fail_sync_row.sql, sql/rpc/mark_server_replaced.sql;
--          sql/RULES.md SYNC BATCH RULE, RETRY RULE, ONE ACTIVE SERVER RULE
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

CREATE FUNCTION public.fail_sync_row(p_id_business bigint, p_id bigint, p_error text)
RETURNS timestamptz
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_next timestamptz;
BEGIN
  UPDATE public.sync_queue SET status = 'pending', attempts = attempts + 1, last_error = pg_catalog.left(p_error, 2000),
         next_attempt_at = pg_catalog.now() + CASE attempts WHEN 0 THEN interval '10 seconds' WHEN 1 THEN interval '30 seconds'
           WHEN 2 THEN interval '1 minute' WHEN 3 THEN interval '2 minutes' ELSE interval '5 minutes' END,
         updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id AND status <> 'completed'
  RETURNING next_attempt_at INTO v_next;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such unsent queue row', 'sync_queue', p_id); END IF;
  UPDATE public.sync_queue SET status = 'pending', updated_at = pg_catalog.now() WHERE id_business = p_id_business AND status = 'in_progress';
  RETURN v_next;
END
$$;
ALTER FUNCTION public.fail_sync_row(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fail_sync_row(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fail_sync_row(bigint, bigint, text) TO fasolya_local_server;

CREATE FUNCTION public.mark_server_replaced(p_id_business bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  UPDATE public.business_sync SET is_replaced = true, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND NOT is_replaced;
END
$$;
ALTER FUNCTION public.mark_server_replaced(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_server_replaced(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_server_replaced(bigint) TO fasolya_local_server;

