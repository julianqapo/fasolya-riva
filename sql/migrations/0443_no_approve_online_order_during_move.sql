-- 0443_no_approve_online_order_during_move.sql
-- RUNS ON: cloud
--
-- WHAT:    set_pending_order_status refuses 'approved' items with SYNC_LOCKDOWN while business_sync.switch_requested_to
--          is set (a mode switch is in progress). Rejecting and expiring stay allowed.
-- WHY:     In hybrid mode an app order is approved on the cloud first (step 2), then put on a local bill (step 3).
--          If a waiter approved an order right as the shop PC locked for a move back to the cloud, step 2 could mark
--          the order 'approved' on the cloud while step 3 failed locally with SYNC_LOCKDOWN, leaving the customer seeing
--          "Approved" with no bill or kitchen ticket once the move completed. Checking switch_requested_to under the
--          same business lock as request_mode_switch, cancel_move_to_cloud and switch_step closes the race atomically.
-- MATCHES: sql/rpc/set_pending_order_status.sql; sql/RULES.md "Approval order" step 2, SYNC BARRIER

-- rpc/set_pending_order_status.sql
CREATE OR REPLACE FUNCTION public.set_pending_order_status(p_items jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_moving boolean; x jsonb;
BEGIN
  -- Mode A only (0078): read under the business lock fn_server_login took, the same lock a mode switch takes
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud-mode business approves its app orders on the cloud', 'business', v_biz);
  END IF;
  -- 0443: while a mode switch is requested (switch_requested_to set), no new app order may be marked 'approved' on the
  -- cloud, serialized under the same business lock as request_mode_switch, cancel_move_to_cloud and switch_step.
  -- Rejecting and expiring stay allowed because they never write a bill on the shop PC.
  SELECT switch_requested_to IS NOT NULL INTO v_moving FROM public.business_sync WHERE id_business = v_biz;
  FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_items, '[]')) LOOP
    IF x ->> 'status' NOT IN ('approved', 'rejected', 'expired') THEN PERFORM public.fn_raise('INVALID_VALUE', 'approved, rejected or expired', NULL, NULL); END IF;
    IF x ->> 'status' = 'approved' AND COALESCE(v_moving, false) THEN
      PERFORM public.fn_raise('SYNC_LOCKDOWN', 'mode switch in progress: approving app orders pauses until the move finishes', 'business_sync', v_biz);
    END IF;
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
ALTER FUNCTION public.set_pending_order_status(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_pending_order_status(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_pending_order_status(jsonb) TO authenticated;
