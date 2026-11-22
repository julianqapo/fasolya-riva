-- cancel_pending_order(p_id_business bigint, p_order_group uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer cancels their order while it still waits for staff: every line of that checkout together, in one
--            statement. A gift wish can be cancelled only while nobody has gifted it. After approval the customer calls
--            the business instead.
-- INPUTS:    the business; the order's group
-- OUTPUT:    {"cancelled": number of lines}
-- TABLES:    reservation_order_pending (update)
-- LOCKS:     the rows by compare-and-set (… AND status = 'pending' AND id_customer_gifter IS NULL)
-- CHECKS:    a customer login; their own waiting order (ORDER_NOT_PENDING); a gifted wish (WISH_ALREADY_GIFTED)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, ORDER_NOT_PENDING, WISH_ALREADY_GIFTED

CREATE FUNCTION public.cancel_pending_order(p_id_business bigint, p_order_group uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  UPDATE public.reservation_order_pending SET status = 'cancelled', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND order_group = p_order_group AND id_customer = v_me AND status = 'pending'
     AND id_customer_gifter IS NULL;
  GET DIAGNOSTICS v_id = ROW_COUNT;
  IF v_id = 0 THEN
    IF EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = p_id_business AND order_group = p_order_group
                 AND id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NOT NULL) THEN
      PERFORM public.fn_raise('WISH_ALREADY_GIFTED', 'It was already gifted and can''t be cancelled', 'reservation_order_pending', NULL);
    END IF;
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'This order can no longer be cancelled', 'reservation_order_pending', NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_pending_order(bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_pending_order(bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_pending_order(bigint, uuid) TO authenticated;
