-- set_pending_order_status(p_items jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Hybrid "Approval order" step 2 (the ticked dishes approved and the unticked rejected, before any goes on a bill
--            there, 2026-12-07), and an order whose own bill closed there set expired: the business's own local server sets waiting app
--            orders approved or rejected on the cloud, each ONLY IF it is still waiting, and learns what each row is now.
--            Refuses 'approved' while a mode switch is in progress (switch_requested_to set, 0443) so a dish can never be marked
--            approved on the cloud while the shop PC locks and finishes moving back to the cloud without a bill line.
-- INPUTS:    [{id, status ('approved' | 'rejected' | 'expired'), id_staff, approved_at, reason}] for this business's rows
-- OUTPUT:    [{id, status}] what each row is after the call (a row the customer cancelled meanwhile shows 'cancelled')
-- TABLES:    business, business_sync (read), reservation_order_pending (update, read)
-- LOCKS:     the business lock (fn_server_login); each row by compare-and-set (… AND status = 'pending')
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); the business is hybrid (SYNC_NOT_HYBRID, 0078:
--            in cloud mode approve_online_order_cloud approves, with the bill lines in the same transaction, so a printer PC's
--            login must never mark an order approved that is on no bill); no mode switch requested when approving
--            (SYNC_LOCKDOWN, 0443: rejecting and expiring stay allowed because they never write to the shop PC's database);
--            valid statuses (INVALID_VALUE); a reject has its reason (NOTE_REQUIRED)
-- CALLED BY: the local server program
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, SYNC_NOT_HYBRID, SYNC_LOCKDOWN, INVALID_VALUE, NOTE_REQUIRED

CREATE FUNCTION public.set_pending_order_status(p_items jsonb)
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
