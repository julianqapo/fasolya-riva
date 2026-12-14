-- get_local_server_status() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner's Shop PC card in Settings (SERVER APPROVAL RULE): whether a shop PC is the business's server and
--            since when, the PC waiting for the owner's answer (who asked and when, and its id, which approve_local_server
--            takes so the owner approves exactly the PC shown), the mode, and whether the owner's POS login is set (needed
--            before switching to the shop PC, LOCAL LOGIN RULE). And what the shop PC last reported (report_local_server,
--            0164): during its first copy, how far it is; afterwards, how many changes wait on it, when the cloud last
--            received some (apply_sync_batch), when the PC last reached the cloud, and sync_problem when something is
--            wrong, worked out on the database's clock so every device says the same:
--              OUT_OF_TOUCH  the shop PC has not reached the cloud for 30 minutes (no internet, switched off): the cloud
--                            copy is old and nothing since then is backed up;
--              STUCK         it reaches the cloud, but changes wait and none has arrived for 30 minutes, counted from
--                            the last arrival, the approval or the switch, whichever is latest (the cloud refuses a
--                            row: RETRY RULE).
--              SWITCH_REFUSED the move back to the cloud stopped: the shop PC found the two copies different (SYNC BARRIER
--                            step 4c, 0171); a person must look before the owner asks again. The PC's refusal names the
--                            request it refused (0326), so a PC clock behind the cloud's no longer hides it.
--            During the move back to the cloud (0171) the card follows it too: "move" is how many changes the shop PC has
--            sent of those it had to send (it reports them in copy_rows / copy_total during the request), and OUT_OF_TOUCH
--            and STUCK keep working, so a move stuck on a silent PC is seen.
--            Once the tables are copied the business works, and the photos follow (0183, IMAGE SYNC RULE): "photos" is how
--            many the PC fetched of those to fetch from the cloud and sent of those to send, while either is not done.
--            Why 30 minutes: the PC reports about every 30 seconds, so a few minutes of silence is a passing blip, and
--            half an hour is long enough that the owner should know.
-- INPUTS:    none
-- OUTPUT:    {"sync_type", "switch_requested_to", "has_server", "approved_at", "owner_pos_login",
--             "pending": null | {"id", "requested_by" (the staff member's username; null when the owner asked), "by_owner", "requested_at"},
--             "copy": null | {"rows", "to_copy"} (only while the active PC's copy is under way),
--             "move": null | {"sent", "to_send"} (only while moving back to the cloud, once the PC reported),
--             "pos_reset_at": null | when the owner's new shop PC password was asked, while the PC has not taken it (0173),
--             "photos": null | {"fetched", "to_fetch", "sent", "to_send"} (only while the active PC still moves photos: 0183),
--             "unsent": null | n, "last_synced_at", "pc_seen_at" (the active PC's last report), "sync_problem": null | code}
-- TABLES:    business, business_sync, staff, system_error_log (read)
-- LOCKS:     the business lock (fn_staff_login), so it never reads in the middle of an approval
-- CHECKS:    the owner only (NO_PERMISSION)
-- CALLED BY: settings (owner), on the cloud address; a hybrid business too, whose cloud copy is otherwise view only
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Reads only.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN

CREATE FUNCTION public.get_local_server_status()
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
