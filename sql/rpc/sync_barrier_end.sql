-- sync_barrier_end(p_id_business bigint, p_moved boolean, p_tables text[], p_requested_at timestamptz DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   The end of the SYNC BARRIER on the shop PC, one of two ways:
--            p_moved true (step 4b of "then, in this order"): the cloud already took over (switch_step('finish_to_cloud'));
--            here Business.sync_type = 'cloud', the request is cleared, consecutive_failed_lockdowns = 0, and the lock stays
--            for good: this PC takes no write again. Called again after a crash between the two, it does the same.
--            p_moved false (step 4c): the tables still differ after one repair; the switch is refused: the lock is taken off
--            (back to normal hybrid work), SYNC_CHECKSUM_MISMATCH (critical, the table names, "switch": true, and the request it
--            refuses: "switch_requested_at", the cloud's own switch_requested_at in seconds since 1970) is logged, and the
--            request stays until the owner asks again after someone looked (sync_barrier_lock).
--            Why the request's own value (0326): the refusal was matched to the request by comparing this PC's clock (the log
--            row's created_at) with the cloud's (switch_requested_at), so a PC clock a few minutes behind never saw its own
--            refusal and locked the restaurant again and again. Example: Riva's PC runs 4 minutes slow; the move is refused at
--            21:02 by its clock, the owner asked at 21:03 by the cloud's, and every round locked, compared and refused again.
-- INPUTS:    the business (the shop PC's own); which way; the tables that differ (p_moved false); the request being refused
--            (p_moved false: the cloud's switch_requested_at, as get_sync_position gave it; NULL from an older program)
-- OUTPUT:    {"state": "moved" | "refused"}
-- TABLES:    business (update: sync_type, local), business_sync (lock, update), system_error_log (through log_system_error)
-- LOCKS:     the business lock, then the business_sync row FOR UPDATE
-- CHECKS:    the business locked (SYNC_NOT_LOCKED); for a refusal, at least one table named (INVALID_VALUE)
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role, with p_moved true only since
--            2026-12-19 (owner: nothing is counted before the move, so nothing refuses it; a refusal made before stays,
--            sync_barrier_lock)
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    SYNC_NOT_LOCKED, INVALID_VALUE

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
         lockdown_last_progress_at = NULL, lockdown_last_progress_count = NULL, lockdown_repaired_at = NULL, updated_at = pg_catalog.now()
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
