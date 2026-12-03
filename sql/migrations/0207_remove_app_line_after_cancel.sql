-- 0207_remove_app_line_after_cancel
--
-- RUNS ON: local
-- WHAT:    remove_app_line_after_cancel and list_removed_app_order_lines, for the shop PC only.
-- WHY:     When the customer cancels after the shop PC already put the dish on a bill, the line comes off
--          the bill in the local database. Stock goes back unless the kitchen already had it. The page
--          shows that from the removed lines, with no file on disk.
--          Example: Sara cancels her burger while the internet is down at the shop. When the PC reaches
--          the cloud it takes the burger off the bill and tells staff to call her.
-- SAFE:    New functions. No table change, nothing to repair.
-- MATCHES: sql/rpc/remove_app_line_after_cancel.sql, sql/rpc/list_removed_app_order_lines.sql

-- sql/rpc/remove_app_line_after_cancel.sql
CREATE FUNCTION public.remove_app_line_after_cancel(p_id_business bigint, p_id_line bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_bill bigint; v_pending bigint; v_done boolean; v_printed boolean; v_parent bigint; v_customer uuid;
        v_closed boolean; v_wasted boolean; v_track bigint; v_step public.order_step; v_status bigint;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT id_reservation, id_reservation_order_pending, is_done, is_printed, parent_order_id, id_customer
    INTO v_bill, v_pending, v_done, v_printed, v_parent, v_customer
    FROM public.reservation_order
   WHERE id_business = p_id_business AND id = p_id_line AND NOT is_deleted;
  IF NOT FOUND OR v_pending IS NULL OR v_parent IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('removed', false);
  END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  IF v_closed THEN RETURN pg_catalog.jsonb_build_object('removed', false); END IF;
  SELECT id, status INTO v_track, v_step FROM public.customer_order_tracking
   WHERE id_business = p_id_business AND id_reservation = v_bill FOR UPDATE;
  -- the ticket already printed, or the cook marked it done: the food is in the kitchen, so it counts as wasted
  v_wasted := v_done OR v_printed;
  UPDATE public.reservation_order
     SET is_deleted = true, is_wasted = v_wasted, deleted_by_staff = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_line AND NOT is_deleted;
  IF NOT FOUND THEN RETURN pg_catalog.jsonb_build_object('removed', false); END IF;
  PERFORM public.fn_log(p_id_business, 'reservation_order', p_id_line, 'update',
    pg_catalog.jsonb_build_object('is_deleted', pg_catalog.jsonb_build_object('old_value', false, 'new_value', true),
      'is_wasted', v_wasted, 'id_reservation_order_pending', v_pending), NULL, v_customer);
  -- no dish left on a delivery or takeaway: stop telling the customer it is being prepared
  IF v_track IS NOT NULL AND v_step IN ('preparing', 'done')
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order
                      WHERE id_business = p_id_business AND id_reservation = v_bill AND parent_order_id IS NULL AND NOT is_deleted) THEN
    INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason)
    VALUES (p_id_business, v_track, 'cancelled', 'You cancelled this order') RETURNING id INTO v_status;
    PERFORM public.fn_log(p_id_business, 'customer_order_tracking', v_status, 'update',
      pg_catalog.jsonb_build_object('status', 'cancelled', 'id_reservation', v_bill), NULL, v_customer);
  END IF;
  RETURN pg_catalog.jsonb_build_object('removed', true, 'is_wasted', v_wasted, 'id_pending', v_pending, 'id_reservation', v_bill);
END
$$;
ALTER FUNCTION public.remove_app_line_after_cancel(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_app_line_after_cancel(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_app_line_after_cancel(bigint, bigint) TO fasolya_local_server;

-- sql/rpc/list_removed_app_order_lines.sql
CREATE FUNCTION public.list_removed_app_order_lines(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', o.id_reservation_order_pending, 'id_line', o.id,
           'id_reservation', o.id_reservation, 'is_wasted', o.is_wasted) ORDER BY o.id_reservation_order_pending), '[]'::jsonb)
    FROM public.reservation_order o
    JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
   WHERE o.id_business = p_id_business AND o.id_reservation_order_pending IS NOT NULL AND o.is_deleted
     AND o.parent_order_id IS NULL AND NOT r.is_discharged
$$;
ALTER FUNCTION public.list_removed_app_order_lines(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_removed_app_order_lines(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_removed_app_order_lines(bigint) TO fasolya_local_server;
