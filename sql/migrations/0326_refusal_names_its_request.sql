-- 0326_refusal_names_its_request
--
-- RUNS ON: local
-- WHAT:    sync_barrier_end takes the request it refuses (p_requested_at, the cloud's switch_requested_at as get_sync_position
--          gave it; last, default NULL, so an older program still calls it) and writes it into its SYNC_CHECKSUM_MISMATCH row
--          ("switch_requested_at", seconds since 1970). sync_barrier_lock matches a refusal to the request by that value; a
--          refusal written before this migration names no request and is still read by its time.
-- WHY:     The refusal was matched to the request by comparing this PC's clock (the log row's created_at) with the cloud's
--          (switch_requested_at). A PC clock a few minutes behind never saw its own refusal: every round locked the
--          restaurant, compared, repaired and refused again, until its clock caught up; one ahead refused the owner's next
--          request without trying. Example: Riva's PC runs 4 minutes slow; the move is refused at 21:02 by its clock, the owner
--          asked at 21:03 by the cloud's, and the restaurant locked again and again.
-- SAFE:    No table changes. sync_barrier_end gets a last input with a default: the 3-input form is dropped and every call
--          with 3 inputs still works. Old refusal rows keep their old reading.
-- MATCHES: sql/rpc/sync_barrier_end.sql, sql/rpc/sync_barrier_lock.sql; sql/RULES.md SYNC BARRIER step 4c
-- TESTS:   sql_test/70_sync.sql (a refusal written by a slow clock still holds its request; a new request starts again; an
--          old row without the request still read by its time); sql_test/attack/47_move_to_cloud.sql M04 (the owner's card)

DROP FUNCTION public.sync_barrier_end(bigint, boolean, text[]);

-- rpc/sync_barrier_end.sql
CREATE FUNCTION public.sync_barrier_end(p_id_business bigint, p_moved boolean, p_tables text[], p_requested_at timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business FOR UPDATE;
  IF NOT FOUND OR NOT s.is_lockdown_mode THEN
    PERFORM public.fn_raise('SYNC_NOT_LOCKED', 'the business is not in the move to the cloud', 'business_sync', p_id_business);
  END IF;
  IF p_moved THEN
    UPDATE public.business SET sync_type = 'cloud' WHERE id = p_id_business;
    UPDATE public.business_sync SET switch_requested_to = NULL, consecutive_failed_lockdowns = 0, updated_at = pg_catalog.now()
     WHERE id_business = p_id_business;
    RETURN pg_catalog.jsonb_build_object('state', 'moved');
  END IF;
  IF COALESCE(pg_catalog.cardinality(p_tables), 0) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the tables that differ', 'business_sync', p_id_business);
  END IF;
  UPDATE public.business_sync SET is_lockdown_mode = false, lockdown_started_at = NULL, lockdown_pending_at_start = NULL,
         lockdown_last_progress_at = NULL, lockdown_last_progress_count = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business;
  PERFORM public.log_system_error(p_id_business, 'sync', 'SYNC_CHECKSUM_MISMATCH',
    pg_catalog.format('the move to the cloud was refused: %s still differ after one repair', pg_catalog.array_to_string(p_tables, ', ')),
    pg_catalog.jsonb_build_object('tables', pg_catalog.to_jsonb(p_tables), 'switch', true)
      || CASE WHEN p_requested_at IS NULL THEN '{}'::jsonb
              ELSE pg_catalog.jsonb_build_object('switch_requested_at', EXTRACT(EPOCH FROM p_requested_at)) END, 'critical');
  RETURN pg_catalog.jsonb_build_object('state', 'refused');
END
$$;
ALTER FUNCTION public.sync_barrier_end(bigint, boolean, text[], timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_end(bigint, boolean, text[], timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_end(bigint, boolean, text[], timestamptz) TO fasolya_local_server;

-- rpc/sync_barrier_lock.sql
CREATE OR REPLACE FUNCTION public.sync_barrier_lock(p_id_business bigint, p_requested_at timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE; v_n integer; v_reason text;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such business on this server', 'business_sync', p_id_business); END IF;
  SELECT pg_catalog.count(*)::integer INTO v_n FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed';
  IF (SELECT sync_type FROM public.business WHERE id = p_id_business) = 'cloud' THEN
    RETURN pg_catalog.jsonb_build_object('state', 'moved', 'pending', v_n);
  ELSIF s.is_replaced THEN
    RETURN pg_catalog.jsonb_build_object('state', 'replaced', 'pending', v_n);
  ELSIF s.is_lockdown_mode THEN
    RETURN pg_catalog.jsonb_build_object('state', 'locked', 'pending', v_n);
  -- step 4c: the copies differed at this request; only a new request from the owner starts again
  ELSIF EXISTS (SELECT 1 FROM public.system_error_log WHERE id_business = p_id_business AND origin = 'local'
                   AND error_code = 'SYNC_CHECKSUM_MISMATCH' AND error_details ->> 'switch' = 'true'
                   -- the refusal names its request (0326): the same value, never two clocks compared; a refusal from before
                   -- 0326 names none and is still read by its time
                   AND CASE WHEN error_details ? 'switch_requested_at'
                            THEN error_details -> 'switch_requested_at' = pg_catalog.to_jsonb(EXTRACT(EPOCH FROM p_requested_at))
                            ELSE created_at >= COALESCE(p_requested_at, '-infinity') END) THEN
    RETURN pg_catalog.jsonb_build_object('state', 'refused', 'pending', v_n);
  END IF;
  v_reason := CASE
    WHEN s.consecutive_failed_lockdowns >= 2 AND s.last_lockdown_failure_at > pg_catalog.now() - interval '1 hour' THEN 'COOLDOWN'
    WHEN NOT s.is_log_download_done THEN 'LOG'
    WHEN EXISTS (SELECT 1 FROM public.product_img WHERE id_business = p_id_business AND local_path IS NOT NULL AND NOT is_uploaded) THEN 'PHOTOS'
    -- the oldest change waiting was refused (unpaid, a row the cloud refuses, no internet): nothing behind it can go (0284)
    WHEN (SELECT attempts FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed' ORDER BY id LIMIT 1) > 0 THEN 'REFUSED'
    WHEN v_n > 100 THEN 'DRAINING' END;
  IF v_reason IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('state', 'waiting', 'reason', v_reason, 'pending', v_n);
  END IF;
  UPDATE public.business_sync SET is_lockdown_mode = true, switch_requested_to = 'cloud', lockdown_started_at = pg_catalog.now(),
         lockdown_pending_at_start = v_n, lockdown_last_progress_at = pg_catalog.now(), lockdown_last_progress_count = v_n,
         updated_at = pg_catalog.now()
   WHERE id_business = p_id_business;
  RETURN pg_catalog.jsonb_build_object('state', 'locked', 'pending', v_n);
END
$$;
ALTER FUNCTION public.sync_barrier_lock(bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.sync_barrier_lock(bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_barrier_lock(bigint, timestamptz) TO fasolya_local_server;
