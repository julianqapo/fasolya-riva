-- 0174_owner_pos_reset_cloud
--
-- RUNS ON: cloud
-- WHAT:    request_owner_pos_password (the owner, with a fresh email login, sets a new shop PC password for a hybrid
--          business; hashed and kept until the PC takes it), confirm_owner_pos_password (the PC says it took it), and
--          get_sync_position / get_local_server_status answer the waiting request (OWNER PASSWORD FROM THE CLOUD RULE).
-- WHY:     An owner who forgot the shop PC password could not get in anywhere: the PC takes only that password, the cloud
--          copy is read only. Example: Riva resets it from her phone at home; the shop PC takes it within 30 seconds.
-- MATCHES: sql/rpc/request_owner_pos_password.sql, sql/rpc/confirm_owner_pos_password.sql, sql/rpc/get_sync_position.sql,
--          sql/rpc/get_local_server_status.sql
CREATE FUNCTION public.request_owner_pos_password(p_password text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_at timestamptz := pg_catalog.now();
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, made in the last 10 minutes
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) <> 'hybrid' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'on the cloud, change it with your username and password login', 'business', l.o_id_business);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND id = l.o_id_staff AND username IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'set your username and password login first', 'staff', l.o_id_staff);
  END IF;
  PERFORM public.fn_check_password(p_password);   -- STAFF PASSWORD RULE
  UPDATE public.business_sync SET pos_reset_hash = extensions.crypt(p_password, extensions.gen_salt('bf', 10)), pos_reset_at = v_at,
         updated_at = v_at
   WHERE id_business = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('requested_at', v_at);
END
$$;
ALTER FUNCTION public.request_owner_pos_password(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_owner_pos_password(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_owner_pos_password(text) TO authenticated;

CREATE FUNCTION public.confirm_owner_pos_password(p_requested_at timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_n integer;
BEGIN
  IF p_requested_at IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'when the password was asked', 'business_sync', v_biz); END IF;
  UPDATE public.business_sync SET pos_reset_hash = NULL, pos_reset_at = NULL, updated_at = pg_catalog.now()
   WHERE id_business = v_biz AND pos_reset_at = p_requested_at;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('cleared', v_n > 0);
END
$$;
ALTER FUNCTION public.confirm_owner_pos_password(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.confirm_owner_pos_password(timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.confirm_owner_pos_password(timestamptz) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_sync_position()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s public.business_sync%ROWTYPE;
BEGIN
  SELECT * INTO s FROM public.business_sync WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('last_applied_queue_id', COALESCE(s.last_applied_queue_id, 0),
    'sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz),
    'switch_requested_to', s.switch_requested_to, 'switch_requested_at', s.switch_requested_at,
    'pos_reset', CASE WHEN s.pos_reset_hash IS NOT NULL THEN pg_catalog.jsonb_build_object('hash', s.pos_reset_hash, 'requested_at', s.pos_reset_at) END);
END
$$;
ALTER FUNCTION public.get_sync_position() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_sync_position() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_sync_position() TO authenticated;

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
    v_seen := NULLIF(GREATEST(COALESCE(s.copy_reported_at, '-infinity'), COALESCE(s.unsent_reported_at, '-infinity')), '-infinity');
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
    'unsent', v_unsent, 'last_synced_at', s.last_synced_at, 'pc_seen_at', v_seen, 'sync_problem', v_problem);
END
$$;
ALTER FUNCTION public.get_local_server_status() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_local_server_status() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_local_server_status() TO authenticated;
