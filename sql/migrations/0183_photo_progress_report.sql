-- 0183_photo_progress_report
--
-- RUNS ON: cloud
-- WHAT:    report_local_server takes the shop PC's photo counts (four new inputs, each with a default, so a PC still on the
--          older version keeps calling it with three); get_local_server_status answers them as "photos" while the PC still
--          moves photos, and counts a photo report as the PC being in touch.
-- WHY:     Owner, 2026-12-01: the photos follow the tables with their own progress bar, percentage and time left, on the
--          owner's Shop PC card too. The old three-input function is dropped in the same step: two versions side by side
--          would make a call with three inputs ambiguous.
-- MATCHES: sql/rpc/report_local_server.sql, sql/rpc/get_local_server_status.sql; sql/RULES.md IMAGE SYNC RULE
DROP FUNCTION public.report_local_server(bigint, bigint, integer);
CREATE FUNCTION public.report_local_server(p_copied bigint, p_to_copy bigint, p_unsent integer, p_photos_fetched integer DEFAULT NULL,
  p_photos_to_fetch integer DEFAULT NULL, p_photos_sent integer DEFAULT NULL, p_photos_to_send integer DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
  v_photos boolean := p_photos_fetched IS NOT NULL;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'only a hybrid business has a shop PC copy and queue', 'business', v_biz);
  END IF;
  IF (p_copied IS NULL) <> (p_to_copy IS NULL) OR (p_copied IS NULL AND p_unsent IS NULL AND NOT v_photos)
     OR COALESCE(p_copied < 0 OR p_copied > p_to_copy, false) OR COALESCE(p_unsent < 0, false)
     -- the photos: all four or none, each done between 0 and its total
     OR (p_photos_to_fetch IS NULL) = v_photos OR (p_photos_sent IS NULL) = v_photos OR (p_photos_to_send IS NULL) = v_photos
     OR COALESCE(p_photos_fetched < 0 OR p_photos_fetched > p_photos_to_fetch OR p_photos_sent < 0 OR p_photos_sent > p_photos_to_send, false) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the rows copied of the rows to copy, the changes waiting, and / or the photos', 'business_sync', v_biz);
  END IF;
  UPDATE public.business_sync
     SET copy_rows          = CASE WHEN p_copied IS NULL THEN copy_rows ELSE p_copied END,
         copy_total         = CASE WHEN p_copied IS NULL THEN copy_total ELSE p_to_copy END,
         copy_reported_at   = CASE WHEN p_copied IS NULL THEN copy_reported_at ELSE pg_catalog.now() END,
         unsent_count       = COALESCE(p_unsent, unsent_count),
         unsent_reported_at = CASE WHEN p_unsent IS NULL THEN unsent_reported_at ELSE pg_catalog.now() END,
         photos_fetched     = CASE WHEN v_photos THEN p_photos_fetched ELSE photos_fetched END,
         photos_to_fetch    = CASE WHEN v_photos THEN p_photos_to_fetch ELSE photos_to_fetch END,
         photos_sent        = CASE WHEN v_photos THEN p_photos_sent ELSE photos_sent END,
         photos_to_send     = CASE WHEN v_photos THEN p_photos_to_send ELSE photos_to_send END,
         photos_reported_at = CASE WHEN v_photos THEN pg_catalog.now() ELSE photos_reported_at END,
         updated_at         = pg_catalog.now()
   WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('ok', true);
END
$$;
ALTER FUNCTION public.report_local_server(bigint, bigint, integer, integer, integer, integer, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.report_local_server(bigint, bigint, integer, integer, integer, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_local_server(bigint, bigint, integer, integer, integer, integer, integer) TO authenticated;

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
           AND e.error_details ->> 'switch' = 'true' AND e.created_at >= s.switch_requested_at) THEN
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
