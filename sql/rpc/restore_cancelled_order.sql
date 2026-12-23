-- restore_cancelled_order(p_id_business bigint, p_order_group uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer sends their own cancelled order back to waiting, because they still want it. Staff cannot do
--            this: the cancel was the customer's, so only they undo it. A waiting order is on no bill (since 2026-12-07 a
--            dish goes on a bill only after the cloud approved it, sql/RULES.md: Approval order), so staff accept it like
--            any waiting order and it gets its first line. An order cancelled before that date whose line the shop PC took
--            off gets no new line when accepted again (ONE LINE PER APP DISH, 0265). The order counts as sent now: the
--            table's guard sets its created_at to this moment, so it waits a fresh 30 minutes before it expires (0245).
--            (Replaced 2026-12-10: "the shop PC has already taken the old bill line off", true only before 2026-12-07.)
-- INPUTS:    the business; the order's group
-- OUTPUT:    {"restored": number of lines}
-- TABLES:    reservation_order_pending (update)
-- LOCKS:     the business lock, then the order's rows FOR UPDATE (LOCK BEFORE READ). Why the business lock (0395): the table counts
--            this customer's waiting orders, and a checkout at the same moment must count this one
-- CHECKS:    a customer login; their own cancelled order (ORDER_NOT_PENDING); a gifted wish stays (the same
--            id_customer_gifter condition as cancel); not while 3 others wait here or 10 were sent in 30 minutes
--            (TOO_MANY_ORDERS, ORDER FLOOD RULE, 0395: the table's trigger)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). The customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, ORDER_NOT_PENDING, TOO_MANY_ORDERS

CREATE FUNCTION public.restore_cancelled_order(p_id_business bigint, p_order_group uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_n bigint;
BEGIN
  v_me := public.fn_customer_login();
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);   -- the business lock, as every new order takes it (ORDER FLOOD RULE, 0395)

  PERFORM 1 FROM public.reservation_order_pending
   WHERE id_business = p_id_business AND order_group = p_order_group AND id_customer = v_me
   FOR UPDATE;

  UPDATE public.reservation_order_pending
     SET status = 'pending', id_staff_approved = NULL, approved_at = NULL, rejected_reason = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND order_group = p_order_group AND id_customer = v_me AND status = 'cancelled'
     AND id_customer_gifter IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'This order can no longer be sent again', 'reservation_order_pending', NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('restored', v_n);
END
$$;
ALTER FUNCTION public.restore_cancelled_order(bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.restore_cancelled_order(bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.restore_cancelled_order(bigint, uuid) TO authenticated;
