-- 0327_refusal_names_its_request_cloud
--
-- RUNS ON: cloud
-- WHAT:    get_local_server_status shows SWITCH_REFUSED when the shop PC's refusal names this request (its
--          error_details "switch_requested_at" equals business_sync.switch_requested_at, in seconds since 1970); a refusal from
--          before 0326 names none and is still read by its time.
-- WHY:     It compared the shop PC's clock (the refusal row's created_at) with the cloud's (switch_requested_at), so with the
--          PC's clock behind, the owner's card never said the move was refused. Example: Riva's PC runs 4 minutes slow; its
--          refusal of 21:02 was older than her request of 21:03, and the card kept saying "Moving back to the cloud".
-- SAFE:    Same inputs and output; no table changes.
-- MATCHES: sql/rpc/get_local_server_status.sql
-- TESTS:   sql_test/attack/47_move_to_cloud.sql M04 (a refusal that names this request shows, written at any time; one that
--          names another request does not)

-- rpc/get_local_server_status.sql
CREATE OR REPLACE FUNCTION public.get_local_server_status()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; s public.business_sync%ROWTYPE; v_type public.sync_type; w record; v_seen timestamptz; v_unsent integer; v_problem text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  SELECT * INTO s FROM public.business_sync WHERE id_business = l.o_id_business;
  SELECT sync_type INTO v_type FROM public.business WHERE id = l.o_id_business;
  SELECT username, is_admin INTO w FROM public.staff WHERE id_business = l.o_id_business AND id = s.pending_requested_by;
  -- only what the active PC reported since it was approved counts (an older PC's numbers mean nothing now); a PC with no
  -- approval time (made active before 0047 kept it) counts from the beginning
  IF s.id_local_server IS NOT NULL THEN
    v_seen := NULLIF(GREATEST(COALESCE(s.copy_reported_at, '-infinity'), COALESCE(s.unsent_reported_at, '-infinity'),
                              COALESCE(s.photos_reported_at, '-infinity')), '-infinity');
    IF v_seen < COALESCE(s.server_approved_at, '-infinity') THEN v_seen := NULL; END IF;
    v_unsent := CASE WHEN s.unsent_reported_at >= COALESCE(s.server_approved_at, '-infinity') THEN s.unsent_count END;
    -- the move back to the cloud refused (SYNC BARRIER step 4c, 0171): the shop PC's SYNC_CHECKSUM_MISMATCH for this
    -- request reached the cloud's log (SYSTEM ERROR LOG SYNC RULE)
    IF v_type = 'hybrid' AND s.switch_requested_to = 'cloud' AND EXISTS (SELECT 1 FROM public.system_error_log e
         WHERE e.id_business = l.o_id_business AND e.origin = 'local' AND e.error_code = 'SYNC_CHECKSUM_MISMATCH'
           AND e.error_details ->> 'switch' = 'true'
           -- the refusal names its request (0326), so the PC's clock is never compared with the cloud's; one from before 0326
           -- names none and is still read by its time
           AND CASE WHEN e.error_details ? 'switch_requested_at'
                    THEN e.error_details -> 'switch_requested_at' = pg_catalog.to_jsonb(EXTRACT(EPOCH FROM s.switch_requested_at))
                    ELSE e.created_at >= s.switch_requested_at END) THEN
      v_problem := 'SWITCH_REFUSED';
    ELSIF v_type = 'hybrid' AND s.switch_requested_to IS DISTINCT FROM 'hybrid' THEN
      v_problem := CASE
        WHEN COALESCE(v_seen, s.server_approved_at, '-infinity') < pg_catalog.now() - interval '30 minutes' THEN 'OUT_OF_TOUCH'
        WHEN v_unsent > 0 AND GREATEST(COALESCE(s.last_synced_at, '-infinity'), COALESCE(s.server_approved_at, '-infinity'),
                          COALESCE(s.switch_requested_at, '-infinity')) < pg_catalog.now() - interval '30 minutes' THEN 'STUCK'
      END;
    END IF;
  END IF;
  RETURN pg_catalog.jsonb_build_object('sync_type', v_type, 'switch_requested_to', s.switch_requested_to,
    'has_server', s.id_local_server IS NOT NULL,
    'approved_at', CASE WHEN s.id_local_server IS NOT NULL THEN s.server_approved_at END,
    'owner_pos_login', EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND is_admin AND username IS NOT NULL),
    'pending', CASE WHEN s.pending_local_server IS NOT NULL THEN pg_catalog.jsonb_build_object('id', s.pending_local_server,
      'requested_by', CASE WHEN w.is_admin THEN NULL ELSE w.username END, 'by_owner', COALESCE(w.is_admin, false),
      'requested_at', s.pending_requested_at) END,
    -- the copy under way: reported by this PC, not finished, and no later "waiting" report (which only comes once it is done)
    'copy', CASE WHEN s.switch_requested_to IS DISTINCT FROM 'cloud' AND s.id_local_server IS NOT NULL AND s.copy_reported_at >= COALESCE(s.server_approved_at, '-infinity') AND s.copy_rows < s.copy_total
                  AND (s.unsent_reported_at IS NULL OR s.unsent_reported_at < s.copy_reported_at)
             THEN pg_catalog.jsonb_build_object('rows', s.copy_rows, 'to_copy', s.copy_total) END,
    -- the move back to the cloud (0171): changes sent of the changes to send, as the shop PC reports them in the same
    -- fields during this request
    'move', CASE WHEN s.switch_requested_to = 'cloud' AND s.id_local_server IS NOT NULL
                      AND s.copy_reported_at >= GREATEST(s.switch_requested_at, COALESCE(s.server_approved_at, '-infinity'))
             THEN pg_catalog.jsonb_build_object('sent', s.copy_rows, 'to_send', s.copy_total) END,
    'pos_reset_at', s.pos_reset_at,
    -- the photos (0183): reported by this PC since its approval, and not all done yet
    'photos', CASE WHEN s.id_local_server IS NOT NULL AND s.photos_reported_at >= COALESCE(s.server_approved_at, '-infinity')
                        AND (s.photos_fetched < s.photos_to_fetch OR s.photos_sent < s.photos_to_send)
             THEN pg_catalog.jsonb_build_object('fetched', s.photos_fetched, 'to_fetch', s.photos_to_fetch,
                    'sent', s.photos_sent, 'to_send', s.photos_to_send) END,
    'unsent', v_unsent, 'last_synced_at', s.last_synced_at, 'pc_seen_at', v_seen, 'sync_problem', v_problem);
END
$$;
ALTER FUNCTION public.get_local_server_status() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_local_server_status() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_local_server_status() TO authenticated;
