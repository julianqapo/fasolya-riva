-- fn_shop_pc_health(p_id_business bigint) RETURNS TABLE (pc_seen_at timestamptz, unsent integer, sync_problem text)
--
-- RUNS ON:   cloud only
-- PURPOSE:   The one place that says how a business's active shop PC is doing, from what it last reported (report_local_server)
--            and what the cloud received (apply_sync_batch), on the database's clock: when the PC last reached the cloud,
--            how many changes wait on it, and the problem, if any (OUT_OF_TOUCH, STUCK, SWITCH_REFUSED: their meaning and
--            why 30 minutes are in get_local_server_status's header). Read by the owner's Shop PC card
--            (get_local_server_status) and by the admin app (admin_list_shop_pcs, 0382), so the owner and Fasolya's team
--            always see the same problem. Moved here from get_local_server_status unchanged (0382).
--            Only what the active PC reported since it was approved counts (an older PC's numbers mean nothing now); a PC
--            with no approval time (made active before 0047 kept it) counts from the beginning.
-- INPUTS:    p_id_business  the business (from the caller's login, or the admin's list)
-- OUTPUT:    one row: pc_seen_at, unsent, sync_problem (all NULL when the business has no shop PC)
-- TABLES:    business, business_sync, system_error_log (read)
-- LOCKS:     none (reads only; get_local_server_status holds the business lock around it)
-- CHECKS:    none: its callers check the login
-- CALLED BY: get_local_server_status, admin_list_shop_pcs
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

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
