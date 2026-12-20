-- 0382_admin_shop_pcs
--
-- RUNS ON: cloud
-- WHAT:    fn_shop_pc_health: how a business's active shop PC is doing (when it last reached the cloud, changes waiting,
--          OUT_OF_TOUCH / STUCK / SWITCH_REFUSED), moved unchanged out of get_local_server_status, which now reads it; and
--          admin_list_shop_pcs, the admin app's shop PC health table (TABLE READ RULE).
-- WHY:     Owner, 2026-12-20: the admin app watches every shop PC. One definition, so the admin and the owner's own Shop PC
--          card never disagree on whether a PC has a problem.
-- SAFE:    get_local_server_status answers exactly as before (same output, the same checks: its tests in
--          sql_test/attack/45_shop_pc_report.sql and 47_move_to_cloud.sql). New functions otherwise.
-- MATCHES: sql/rpc/fn_shop_pc_health.sql, sql/rpc/get_local_server_status.sql, sql/rpc/admin_list_shop_pcs.sql
-- TESTS:   sql_test/attack/121_admin_shop_pcs.sql

-- sql/rpc/fn_shop_pc_health.sql
CREATE FUNCTION public.fn_shop_pc_health(p_id_business bigint)
RETURNS TABLE (pc_seen_at timestamptz, unsent integer, sync_problem text)
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE; v_type public.sync_type;
BEGIN
  SELECT * INTO s FROM public.business_sync y WHERE y.id_business = p_id_business;
  SELECT b.sync_type INTO v_type FROM public.business b WHERE b.id = p_id_business;
  IF s.id_local_server IS NOT NULL THEN
    pc_seen_at := NULLIF(GREATEST(COALESCE(s.copy_reported_at, '-infinity'), COALESCE(s.unsent_reported_at, '-infinity'),
                                  COALESCE(s.photos_reported_at, '-infinity')), '-infinity');
    IF pc_seen_at < COALESCE(s.server_approved_at, '-infinity') THEN pc_seen_at := NULL; END IF;
    unsent := CASE WHEN s.unsent_reported_at >= COALESCE(s.server_approved_at, '-infinity') THEN s.unsent_count END;
    -- the move back to the cloud refused (SYNC BARRIER step 4c, 0171): the shop PC's SYNC_CHECKSUM_MISMATCH for this
    -- request reached the cloud's log (SYSTEM ERROR LOG SYNC RULE)
    IF v_type = 'hybrid' AND s.switch_requested_to = 'cloud' AND EXISTS (SELECT 1 FROM public.system_error_log e
         WHERE e.id_business = p_id_business AND e.origin = 'local' AND e.error_code = 'SYNC_CHECKSUM_MISMATCH'
           AND e.error_details ->> 'switch' = 'true'
           -- the refusal names its request (0326), so the PC's clock is never compared with the cloud's; one from before 0326
           -- names none and is still read by its time
           AND CASE WHEN e.error_details ? 'switch_requested_at'
                    THEN e.error_details -> 'switch_requested_at' = pg_catalog.to_jsonb(EXTRACT(EPOCH FROM s.switch_requested_at))
                    ELSE e.created_at >= s.switch_requested_at END) THEN
      sync_problem := 'SWITCH_REFUSED';
    ELSIF v_type = 'hybrid' AND s.switch_requested_to IS DISTINCT FROM 'hybrid' THEN
      sync_problem := CASE
        WHEN COALESCE(pc_seen_at, s.server_approved_at, '-infinity') < pg_catalog.now() - interval '30 minutes' THEN 'OUT_OF_TOUCH'
        WHEN unsent > 0 AND GREATEST(COALESCE(s.last_synced_at, '-infinity'), COALESCE(s.server_approved_at, '-infinity'),
                          COALESCE(s.switch_requested_at, '-infinity')) < pg_catalog.now() - interval '30 minutes' THEN 'STUCK'
      END;
    END IF;
  END IF;
  RETURN NEXT;
END
$$;
ALTER FUNCTION public.fn_shop_pc_health(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_shop_pc_health(bigint) FROM PUBLIC;

-- sql/rpc/get_local_server_status.sql (now reads fn_shop_pc_health)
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
  -- how the active shop PC is doing: one definition, shared with the admin app (fn_shop_pc_health, 0382)
  SELECT h.pc_seen_at, h.unsent, h.sync_problem INTO v_seen, v_unsent, v_problem FROM public.fn_shop_pc_health(l.o_id_business) h;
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

-- sql/rpc/admin_list_shop_pcs.sql
CREATE FUNCTION public.admin_list_shop_pcs(p_show text, p_search text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pat text; v_out jsonb;
BEGIN
  PERFORM public.fn_admin_login(false);
  IF p_show IS NULL OR p_show NOT IN ('all', 'problem', 'waiting')
     OR p_sort IS NULL OR p_sort NOT IN ('name', 'pc_seen_at', 'unsent', 'server_version', 'errors_24h') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known show and sort, a search of at most 100 characters, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  -- the typed text matches anywhere; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH pcs AS (
    SELECT b.id, b.name::text AS name, b.organization_slug::text AS organization_slug, t.name::text AS business_type,
           b.sync_type::text AS sync_type, y.switch_requested_to::text AS switch_requested_to, y.id_local_server IS NOT NULL AS has_server,
           CASE WHEN y.id_local_server IS NOT NULL THEN y.server_approved_at END AS approved_at,
           y.server_version::text AS server_version, y.server_version_at, h.pc_seen_at, h.unsent, y.last_synced_at, h.sync_problem,
           CASE WHEN y.pending_local_server IS NOT NULL THEN y.pending_requested_at END AS waiting_since,
           (SELECT pg_catalog.count(*) FROM public.system_error_log e
             WHERE e.id_business = b.id AND e.severity IN ('warning', 'critical') AND e.created_at > pg_catalog.now() - interval '24 hours') AS errors_24h
      FROM public.business b
      JOIN public.business_type t ON t.id = b.id_business_type
      JOIN public.business_sync y ON y.id_business = b.id
      CROSS JOIN LATERAL public.fn_shop_pc_health(b.id) h
     WHERE b.closed_at IS NULL AND (y.id_local_server IS NOT NULL OR y.pending_local_server IS NOT NULL)
  ), shown AS (
    SELECT * FROM pcs
     WHERE CASE p_show WHEN 'problem' THEN pcs.sync_problem IS NOT NULL WHEN 'waiting' THEN pcs.waiting_since IS NOT NULL ELSE true END
       AND (v_pat IS NULL OR pcs.name ILIKE v_pat OR pcs.organization_slug ILIKE v_pat)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN pg_catalog.lower(shown.name) END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN pg_catalog.lower(shown.name) END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'pc_seen_at' THEN shown.pc_seen_at END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'pc_seen_at' THEN shown.pc_seen_at END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'unsent' THEN shown.unsent WHEN 'errors_24h' THEN shown.errors_24h END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'unsent' THEN shown.unsent WHEN 'errors_24h' THEN shown.errors_24h END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'server_version' THEN pg_catalog.string_to_array(shown.server_version, '.')::integer[] END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'server_version' THEN pg_catalog.string_to_array(shown.server_version, '.')::integer[] END DESC NULLS LAST,
             shown.id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(r) - 'n' ORDER BY r.n) FROM ranked r
                       WHERE r.n > p_offset AND r.n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'problems', (SELECT pg_catalog.count(*) FROM pcs WHERE pcs.sync_problem IS NOT NULL),
    'waiting', (SELECT pg_catalog.count(*) FROM pcs WHERE pcs.waiting_since IS NOT NULL))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.admin_list_shop_pcs(text, text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_shop_pcs(text, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_shop_pcs(text, text, text, boolean, integer) TO authenticated;
