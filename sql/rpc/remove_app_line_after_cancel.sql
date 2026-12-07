-- remove_app_line_after_cancel(p_id_business bigint, p_id_line bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   Hybrid APPROVAL CHECK: the cloud row is cancelled, rejected or expired, and this bill line came from it.
--            The line comes off the bill. Stock goes back, unless the kitchen ticket already printed or the line is
--            done, in which case the same quantity is wasted (the kitchen already had it). A delivery or takeaway
--            whose bill has no dish left is marked cancelled, so the customer's phone does not keep saying preparing.
--            Staff cannot put the cloud row back: only the customer can send a cancelled order again.
-- INPUTS:    the business (the shop PC's own); the bill line (read by the shop PC from its own database)
-- OUTPUT:    {"removed": false} when there is nothing to do; otherwise {"removed": true, "is_wasted": bool,
--            "id_pending": the app order, "id_reservation": the bill}
-- TABLES:    reservation (lock), reservation_order (update), customer_order_tracking (lock), order_status (insert), log
-- LOCKS:     the business lock (fn_block_on_lockdown); the bill FOR UPDATE; the tracking row FOR UPDATE; the line by
--            compare-and-set (… AND is_deleted = false). The cancel trigger then locks the product (bill → tracking → product)
-- CHECKS:    the line is in this business, came from an app order, and its bill is open. A missing line, a line of
--            another business, a split child, a closed bill or a line already off returns removed false and writes nothing
-- CALLED BY: nothing since 2026-12-07 (owner): an app dish goes on a bill only once the cloud approved it, and an approved
--            order never changes on the cloud, so no line is taken off because of the cloud any more (sql/RULES.md,
--            Approval order). Kept because the schema only grows (CLAUDE.md section 2, Database rules 1).
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins: it takes the business as an input.
--            SET search_path = ''.
-- ERRORS:    those of fn_block_on_lockdown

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
