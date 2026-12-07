-- cancel_online_order(p_id_customer_order_tracking bigint, p_reason text, p_is_wasted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Staff cancel an approved delivery or takeaway order (the customer phoned, the kitchen ran out), in one step:
--            refused while the customer has paid anything (refund first), every line comes off the bill (stock back,
--            or wasted), the customer sees 'cancelled' with the reason, and the empty bill closes.
-- INPUTS:    the order; the reason shown to the customer; whether the food was already made (wasted)
-- OUTPUT:    {"id": the row}
-- TABLES:    reservation, customer_order_tracking (lock), reservation_order (update), order_status (insert), log
-- LOCKS:     business lock and staff row; the bill, then the tracking row, FOR UPDATE
-- CHECKS:    permission 'online_orders'; the order in this business (NOT_FOUND); still preparing or done (STATUS_ALREADY_CHANGED); a reason
--            (NOTE_REQUIRED); nothing paid (REFUND_FIRST)
-- CALLED BY: online orders page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, STATUS_ALREADY_CHANGED, NOTE_REQUIRED, REFUND_FIRST

CREATE FUNCTION public.cancel_online_order(p_id_customer_order_tracking bigint, p_reason text, p_is_wasted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_bill bigint; v_paid numeric; v_status public.order_step;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');

  IF pg_catalog.btrim(COALESCE(p_reason, '')) = '' THEN PERFORM public.fn_raise('NOTE_REQUIRED', 'say why, the customer sees it', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT id_reservation INTO v_bill FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order not found', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT paid INTO v_paid FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  SELECT status INTO v_status FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking FOR UPDATE;
  IF v_status NOT IN ('preparing', 'done') THEN
    PERFORM public.fn_raise('STATUS_ALREADY_CHANGED', 'the order is on its way or handed over', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
  IF v_paid > 0 THEN PERFORM public.fn_raise('REFUND_FIRST', 'refund what the customer paid first', 'reservation', v_bill); END IF;
  UPDATE public.reservation_order SET is_deleted = true, is_wasted = COALESCE(p_is_wasted, false), deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id_reservation = v_bill AND parent_order_id IS NULL AND NOT is_deleted;
  INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason)
  VALUES (l.o_id_business, p_id_customer_order_tracking, 'cancelled', p_reason) RETURNING id INTO v_id;
  PERFORM public.discharge_reservation(l.o_id_business, v_bill);
  PERFORM public.fn_log(l.o_id_business, 'customer_order_tracking', v_id, 'update', pg_catalog.jsonb_build_object('status', 'cancelled', 'reason', p_reason, 'id_reservation', v_bill), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_online_order(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_online_order(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_online_order(bigint, text, boolean) TO authenticated;
