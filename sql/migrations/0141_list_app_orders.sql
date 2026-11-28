-- 0141_list_app_orders
--
-- RUNS ON: both
-- WHAT:    New list_app_orders: the Online orders page's Approved table (the app's takeaway and delivery orders on a bill
--          and still on their way, with their step), sorted, counted and paged in the database, 50 a page (TABLE READ RULE).
-- WHY:     Owner's decisions, 2026-11-27: Online orders as designed in parked/apple-design/studio.html shows, beside the
--          waiting orders, the approved ones, each moved step by step (Ready, On the way, Delivered or Picked up) or
--          cancelled. Example: a delivery approved at 14:02 had no screen where staff could mark it on the way, so the
--          customer's app showed "Preparing" until the bill closed.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_app_orders.sql; sql/RULES.md TABLE READ RULE

-- sql/rpc/list_app_orders.sql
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
