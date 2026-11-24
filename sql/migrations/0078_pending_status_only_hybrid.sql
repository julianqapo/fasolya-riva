-- 0078_pending_status_only_hybrid
--
-- RUNS ON: cloud
-- WHAT:    set_pending_order_status refuses a business that is not hybrid (SYNC_NOT_HYBRID). switch_step('finish_to_cloud')
--          first sets approved every waiting app order whose line is already on a bill (the APPROVAL CHECK's last run),
--          because from that moment set_pending_order_status refuses the business.
-- WHY:     set_pending_order_status is step 2 of the hybrid approval (Mode A): the local server already put the lines on a
--          bill. In cloud mode (Mode B) approve_online_order_cloud does the bill lines and the status in one transaction,
--          but the printer PC's login (login_kind 'server') could still call set_pending_order_status and mark an order
--          approved that is on no bill. Example: Riva's café is in cloud mode with a PC only for printing; a bug on that PC,
--          or its copied device token, marks Sara's 2 burgers approved; no ticket prints, nobody is charged, Sara waits for
--          food that never comes, and staff cannot approve it any more (it is no longer waiting).
--          The switch part: a line approved on the local server while the internet was down, whose step 2 had not reached
--          the cloud when the business switched to cloud, would stay 'waiting' and expire after 30 minutes while the dish is
--          on a bill; the switch now finishes it from the synced line itself.
-- MATCHES: sql/rpc/set_pending_order_status.sql, sql/rpc/switch_step.sql; sql/RULES.md "Approval order" step 2, SYNC BARRIER
--          step 4a, ERROR LAYERS RULE (SYNC_NOT_HYBRID)

-- rpc/set_pending_order_status.sql
CREATE OR REPLACE FUNCTION public.set_pending_order_status(p_items jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); x jsonb;
BEGIN
  -- Mode A only (0078): read under the business lock fn_server_login took, the same lock a mode switch takes
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud-mode business approves its app orders on the cloud', 'business', v_biz);
  END IF;
  FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_items, '[]')) LOOP
    IF x ->> 'status' NOT IN ('approved', 'rejected', 'expired') THEN PERFORM public.fn_raise('INVALID_VALUE', 'approved, rejected or expired', NULL, NULL); END IF;
    IF x ->> 'status' = 'rejected' AND pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '' THEN PERFORM public.fn_raise('NOTE_REQUIRED', 'a reject needs its reason', NULL, NULL); END IF;
    UPDATE public.reservation_order_pending
       SET status = (x ->> 'status')::public.pending_status,
           id_staff_approved = CASE WHEN x ->> 'status' <> 'expired' THEN (x ->> 'id_staff')::bigint END,
           approved_at = CASE WHEN x ->> 'status' <> 'expired' THEN COALESCE((x ->> 'approved_at')::timestamptz, pg_catalog.now()) END,
           rejected_reason = CASE WHEN x ->> 'status' = 'rejected' THEN x ->> 'reason' END,
           id_reservation_gifter = CASE WHEN x ->> 'status' = 'approved' THEN id_reservation_gifter END,
           id_customer_gifter = CASE WHEN x ->> 'status' = 'approved' THEN id_customer_gifter END,
           updated_at = pg_catalog.now()
     WHERE id_business = v_biz AND id = (x ->> 'id')::bigint AND status = 'pending';
  END LOOP;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'status', p.status))
    FROM public.reservation_order_pending p WHERE p.id_business = v_biz
     AND p.id IN (SELECT (y ->> 'id')::bigint FROM pg_catalog.jsonb_array_elements(COALESCE(p_items, '[]')) y)), '[]'::jsonb);
END
$$;

-- rpc/switch_step.sql
CREATE OR REPLACE FUNCTION public.switch_step(p_step text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_req text;
BEGIN
  SELECT switch_requested_to INTO v_req FROM public.business_sync WHERE id_business = v_biz;
  IF p_step = 'freeze_for_hybrid' AND v_req = 'hybrid' THEN
    UPDATE public.business SET sync_type = 'hybrid' WHERE id = v_biz;
    UPDATE public.business_sync SET last_applied_queue_id = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  -- step 3 only after step 2 froze the cloud (sync_type is already 'hybrid'): never two places taking writes at once
  ELSIF p_step = 'hybrid_started' AND v_req = 'hybrid' AND (SELECT sync_type FROM public.business WHERE id = v_biz) = 'hybrid' THEN
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSIF p_step = 'finish_to_cloud' AND v_req = 'cloud' THEN
    -- APPROVAL CHECK, last time (0078): from now on set_pending_order_status refuses this business, so a line approved on the
    -- local server whose step 2 never reached the cloud is finished here, from the line itself (synced and compared by the
    -- barrier); otherwise the order would expire while it is on a bill
    UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at,
           updated_at = pg_catalog.now()
      FROM public.reservation_order ro
     WHERE p.id_business = v_biz AND p.status = 'pending'
       AND ro.id_business = v_biz AND ro.id_reservation_order_pending = p.id;
    UPDATE public.business SET sync_type = 'cloud' WHERE id = v_biz;
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSE
    PERFORM public.fn_raise('INVALID_VALUE', 'this step does not match the switch in progress', 'business_sync', v_biz);
  END IF;
  RETURN pg_catalog.jsonb_build_object('sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz));
END
$$;
