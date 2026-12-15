-- cancel_online_order(p_id_customer_order_tracking bigint, p_reason text, p_is_wasted boolean, p_request_key uuid DEFAULT NULL)
--   RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Staff cancel an approved delivery or takeaway order (the customer phoned, the kitchen ran out), in one step:
--            refused while the customer has paid anything (refund first), every line comes off the bill (stock back,
--            or wasted), the customer sees 'cancelled' with the reason, and the empty bill closes.
-- INPUTS:    the order; the reason shown to the customer; whether the food was already made (wasted); p_request_key (REQUEST
--            KEY RULE, 0251): "Try again" after a lost reply returns the first result; the same key with the other wasted
--            choice is REQUEST_KEY_REUSED. Example: the cancel was saved, the reply lost, and Try again said "Someone else
--            moved this order", which read like it had gone out for delivery. Last and with a default (Going back).
-- OUTPUT:    {"id": the row}
-- TABLES:    request_key, reservation, customer_order_tracking (lock), reservation_order (update), order_status (insert), log
-- LOCKS:     business lock and staff row, request_key; the bill, then the tracking row, FOR UPDATE
-- CHECKS:    permission 'online_orders'; the order in this business (NOT_FOUND); not already cancelled (ALREADY_CANCELLED, 0251:
--            before, "on its way or handed over"); still preparing or done (STATUS_ALREADY_CHANGED); a reason
--            (NOTE_REQUIRED); nothing paid (REFUND_FIRST)
-- CALLED BY: online orders page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Keyed (0251).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ALREADY_CANCELLED, STATUS_ALREADY_CHANGED, NOTE_REQUIRED, REFUND_FIRST,
--            REQUEST_KEY_REUSED,
--            PRODUCT_REMOVED (stock going back on a removed product, by trigger: REMOVED PRODUCT RULE, 0346)

CREATE FUNCTION public.cancel_online_order(p_id_customer_order_tracking bigint, p_reason text, p_is_wasted boolean, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_bill bigint; v_paid numeric; v_status public.order_step; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0251)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_online_order',
      pg_catalog.jsonb_build_object('t', p_id_customer_order_tracking, 'w', COALESCE(p_is_wasted, false)));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;

  IF pg_catalog.btrim(COALESCE(p_reason, '')) = '' THEN PERFORM public.fn_raise('NOTE_REQUIRED', 'say why, the customer sees it', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT id_reservation INTO v_bill FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order not found', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT paid INTO v_paid FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  SELECT status INTO v_status FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking FOR UPDATE;
  IF v_status = 'cancelled' THEN   -- another tablet cancelled it: said so, never "on its way" (0251)
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this order is already cancelled', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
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
  v_out := pg_catalog.jsonb_build_object('id', v_id);
  IF p_request_key IS NOT NULL THEN RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_out); END IF;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.cancel_online_order(bigint, text, boolean, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_online_order(bigint, text, boolean, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_online_order(bigint, text, boolean, uuid) TO authenticated;
