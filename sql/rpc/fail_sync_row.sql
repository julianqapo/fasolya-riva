-- fail_sync_row(p_id_business bigint, p_id bigint, p_error text) RETURNS timestamptz
--
-- RUNS ON:   local only
-- PURPOSE:   RETRY RULE: a batch the cloud did not save. The row it failed on (the one the cloud named, FAILING ROW, or the
--            batch's first row when the cloud could not be reached) stays 'pending' with attempts + 1, the error, and its
--            next try after 10 s, 30 s, 1 min, 2 min, then every 5 minutes, forever: no 'failed' state, no manual retry.
--            Every other row of the batch goes back to 'pending' as it was (the batch was all or nothing).
-- INPUTS:    the business (the shop PC's own); the queue row that failed; the error as the cloud or the network gave it
-- OUTPUT:    the row's next try
-- TABLES:    sync_queue (update)
-- LOCKS:     the rows, by their UPDATEs
-- CHECKS:    a row of this business (NOT_FOUND)
-- CALLED BY: the local server's sync worker, its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    NOT_FOUND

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
