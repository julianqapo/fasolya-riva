-- list_my_orders() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer's own app orders: waiting ones (and why one was rejected or expired) and approved delivery / takeaway
--            orders with their current step.
--            Only the current customer account's: an account opened again after deletion starts empty (0082).
-- INPUTS:    none
-- OUTPUT:    {waiting: […], tracking: […]}
-- TABLES:    reservation_order_pending, customer_order_tracking, reservation (read: a delivery counts from its bill's time)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.list_my_orders()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN pg_catalog.jsonb_build_object(
    'waiting', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', id_business, 'order_group', order_group, 'id', id,
       'id_product', id_product, 'quantity', quantity, 'status', status, 'rejected_reason', rejected_reason, 'is_gift_wish', is_gift_wish) ORDER BY id DESC)
       FROM public.reservation_order_pending WHERE id_customer = v_me AND created_at > pg_catalog.now() - interval '30 days'
         AND created_at >= public.fn_rls_customer_since()), '[]'::jsonb),   -- only this account's (0082)
    'tracking', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', t.id_business, 'id', t.id, 'order_type', t.order_type,
       'status', t.status) ORDER BY t.id DESC) FROM public.customer_order_tracking t
       JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
      WHERE t.id_customer = v_me AND r.created_at >= public.fn_rls_customer_since()), '[]'::jsonb));   -- only this account's (0082)
END
$$;
ALTER FUNCTION public.list_my_orders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_orders() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_orders() TO authenticated;
