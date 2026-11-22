-- set_order_status(p_id_customer_order_tracking bigint, p_status public.order_step) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Staff tap a delivery or takeaway order's next step: done, shipping, delivered, picked_up. 'preparing' is set
--            only by the approval and 'cancelled' only by cancel_online_order (which also refunds, removes the food
--            and closes the bill). 'done' sends the customer's push (CLAUDE.md section 8).
-- INPUTS:    the order; the next step
-- OUTPUT:    {"id": the row}
-- TABLES:    customer_order_tracking (lock, by trigger), order_status (insert), log
-- LOCKS:     business lock and staff row; the tracking row FOR UPDATE (by trigger)
-- CHECKS:    permission 'online_orders'; the order in this business (NOT_FOUND); not 'preparing' or 'cancelled' (STATUS_NOT_ALLOWED); the next valid
--            step (STATUS_ALREADY_CHANGED, by trigger)
-- CALLED BY: online orders page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, STATUS_NOT_ALLOWED, STATUS_ALREADY_CHANGED

CREATE FUNCTION public.set_order_status(p_id_customer_order_tracking bigint, p_status public.order_step)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');

  IF p_status IS NULL OR p_status IN ('preparing', 'cancelled') THEN
    PERFORM public.fn_raise('STATUS_NOT_ALLOWED', 'preparing is set by the approval, cancelled by cancel_online_order', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
  PERFORM 1 FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order not found', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, p_id_customer_order_tracking, p_status)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'order_status', v_id, 'insert', pg_catalog.jsonb_build_object('status', p_status, 'id_customer_order_tracking', p_id_customer_order_tracking), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_order_status(bigint, public.order_step) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_order_status(bigint, public.order_step) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_order_status(bigint, public.order_step) TO authenticated;
