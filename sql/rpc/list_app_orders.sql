-- list_app_orders(p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Online orders page's Approved table (TABLE READ RULE): the app's takeaway and delivery orders already on a
--            bill and still on their way (preparing, ready, or on the way), sorted, counted and paged here, 50 a page; each
--            with its bill, its step and when that step began, the delivery phone and address, the bill's total, and the
--            customer's id (the page reads the name from the cloud's customer list, as it does for the waiting orders).
--            Staff move each order to its next step (set_order_status) or cancel it (cancel_online_order).
-- INPUTS:    p_sort        the column: 'bill', 'type', 'step' or 'total'
--            p_descending  true = the newest, last or largest first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, id_reservation, order_type, status, since, id_customer, delivery_phone, delivery_address, final_total,
--             paid}], "total": every order on its way}; final_total and paid in the base currency
-- TABLES:    customer_order_tracking, order_status, reservation (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with online_orders (fn_staff_login: NO_PERMISSION); a known sort and an offset of 0 to 100,000
--            (INVALID_VALUE)
-- CALLED BY: staff app: Online orders (shared/services/supabase/online-orders.ts, approved)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_app_orders(p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  IF p_sort IS NULL OR p_sort NOT IN ('bill', 'type', 'step', 'total') OR p_descending IS NULL OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH shown AS (   -- the orders still on their way, each with when its step began
    SELECT k.id, k.id_reservation, k.order_type, k.status, k.id_customer, k.delivery_phone, k.delivery_address, r.final_total, r.paid,
           (SELECT pg_catalog.max(s.created_at) FROM public.order_status s WHERE s.id_business = k.id_business AND s.id_customer_order_tracking = k.id) AS since,
           CASE k.status WHEN 'preparing' THEN 1 WHEN 'done' THEN 2 ELSE 3 END AS step_order
      FROM public.customer_order_tracking k
      JOIN public.reservation r ON r.id_business = k.id_business AND r.id = k.id_reservation
     WHERE k.id_business = l.o_id_business AND k.status IN ('preparing', 'done', 'shipping')
  ), ranked AS (   -- the chosen column, then the bill, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'type' THEN order_type::text END END ASC,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'type' THEN order_type::text END END DESC,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'step' THEN step_order WHEN 'total' THEN final_total END END ASC,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'step' THEN step_order WHEN 'total' THEN final_total END END DESC,
             CASE WHEN p_descending THEN id_reservation END DESC, id_reservation) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'id_reservation', id_reservation, 'order_type', order_type,
              'status', status, 'since', since, 'id_customer', id_customer, 'delivery_phone', delivery_phone, 'delivery_address', delivery_address,
              'final_total', final_total, 'paid', paid) ORDER BY n) FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_app_orders(text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_app_orders(text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_app_orders(text, boolean, integer) TO authenticated;
