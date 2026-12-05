-- 0226_late_dish_only_while_preparing
--
-- RUNS ON: both
-- WHAT:    approve_online_order puts a delivery or takeaway line on the bill it is given (its order's accepted lines, 0223)
--          only while that order is still 'preparing'; 'done' or 'shipping', the line gets a bill of its own.
-- WHY:     0225 joined it to that bill as long as the bill was open. A delivery's bill stays open until the driver brings the
--          cash, and an order's step never goes back to 'preparing', so the line was billed on an order that already left.
--          Example: Sara's burger left with the driver; her fries, accepted late, were printed onto that bill, she paid for
--          them, and they stayed in the kitchen.
-- SAFE:    The same function and inputs; an order still 'preparing', an on-site order and a gift are answered exactly as before.
-- MATCHES: sql/rpc/approve_online_order.sql

-- rpc/approve_online_order.sql
CREATE OR REPLACE FUNCTION public.approve_online_order(p_id_business bigint, p_id_staff bigint, p_lines jsonb, p_order_type public.order_type,
  p_id_customer uuid, p_id_reservation bigint, p_delivery_phone text, p_delivery_address text,
  p_id_reservation_gift_receiver bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_bill bigint; v_track bigint; ln jsonb; v_ids jsonb := '[]'::jsonb; v_line bigint;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  PERFORM 1 FROM public.staff WHERE id_business = p_id_business AND id = p_id_staff AND is_active AND NOT is_deleted FOR SHARE;
  IF NOT FOUND OR NOT public.fn_has_permission(p_id_business, p_id_staff, 'online_orders') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission online_orders needed', 'staff', p_id_staff);
  END IF;
  IF p_lines IS NULL OR pg_catalog.jsonb_array_length(p_lines) = 0
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x WHERE (x ->> 'price_shown') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'no lines to approve, or a line without the price the customer was shown', NULL, NULL);
  END IF;
  SELECT ro.id_reservation INTO v_bill FROM public.reservation_order ro
   WHERE ro.id_business = p_id_business AND NOT ro.is_deleted
     AND ro.id_reservation_order_pending IN (SELECT (x ->> 'id_pending')::bigint FROM pg_catalog.jsonb_array_elements(p_lines) x)
   LIMIT 1;
  IF v_bill IS NULL THEN
    v_bill := p_id_reservation;
    -- 0226: a delivery or takeaway joins the given bill (its order's accepted lines) only while that order is still being
    -- cooked: once 'done' or 'shipping' the food is at the counter or on the road, and its step can never go back to
    -- 'preparing', so the line would be billed on an order that already left. Then it gets a bill of its own, below.
    -- Example: Sara's burger left with the driver, her bill open until he brings the cash; her fries, accepted late, were
    -- printed onto that bill, she paid for them and they stayed in the kitchen.
    IF v_bill IS NOT NULL AND p_order_type IN ('delivery', 'takeaway') THEN
      SELECT r.id INTO v_bill FROM public.reservation r
        JOIN public.customer_order_tracking t ON t.id_business = r.id_business AND t.id_reservation = r.id
       WHERE r.id_business = p_id_business AND r.id = p_id_reservation AND NOT r.is_discharged AND t.status = 'preparing'
         FOR UPDATE OF r, t;
    END IF;
    IF v_bill IS NULL THEN
      -- ORDER SENT AGAIN RULE (0218): its lines were taken off, but its own bill still waits for them
      SELECT r.id INTO v_bill FROM public.reservation r
        JOIN public.customer_order_tracking t ON t.id_business = r.id_business AND t.id_reservation = r.id
       WHERE r.id_business = p_id_business AND NOT r.is_discharged AND t.status = 'preparing'
         AND EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = r.id_business AND ro.id_reservation = r.id
                        AND ro.id_reservation_order_pending IN (SELECT (x ->> 'id_pending')::bigint FROM pg_catalog.jsonb_array_elements(p_lines) x))
       ORDER BY r.id DESC LIMIT 1 FOR UPDATE OF r, t;
    END IF;
    IF v_bill IS NULL THEN
      INSERT INTO public.reservation (id_business, order_type) VALUES (p_id_business, p_order_type) RETURNING id INTO v_bill;
      IF p_order_type IN ('delivery', 'takeaway') THEN
        INSERT INTO public.customer_order_tracking (id_business, id_reservation, order_type, id_customer, delivery_phone, delivery_address)
        VALUES (p_id_business, v_bill, p_order_type, p_id_customer, p_delivery_phone, p_delivery_address) RETURNING id INTO v_track;
        INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (p_id_business, v_track, 'preparing');
      END IF;
    END IF;
  END IF;
  FOR ln IN SELECT x FROM pg_catalog.jsonb_array_elements(p_lines) x ORDER BY (x ->> 'id_pending')::bigint LOOP
    v_line := public.fn_place_order_line(p_id_business, p_id_staff, v_bill, (ln ->> 'id_product')::bigint, (ln ->> 'quantity')::numeric,
      ln ->> 'note', NULL, (ln ->> 'id_pending')::bigint, p_id_customer, p_id_reservation_gift_receiver);
    -- SHOWN PRICE RULE: the line was billed at today's price (LINE PRICE RULE, read under its lock); it must be the one shown
    IF (SELECT price_sell FROM public.reservation_order WHERE id_business = p_id_business AND id = v_line) <> (ln ->> 'price_shown')::bigint THEN
      PERFORM public.fn_raise('PRICE_CHANGED', pg_catalog.format('the price of product %s changed after the customer ordered: reject the order so they can order again',
        ln ->> 'id_product'), 'product', (ln ->> 'id_product')::bigint);
    END IF;
    v_ids := v_ids || pg_catalog.to_jsonb((ln ->> 'id_pending')::bigint);
  END LOOP;
  PERFORM public.fn_log(p_id_business, 'reservation', v_bill, 'update', pg_catalog.jsonb_build_object('approved_online_order', v_ids), p_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_reservation', v_bill, 'approved', v_ids);
END
$$;
ALTER FUNCTION public.approve_online_order(bigint, bigint, jsonb, public.order_type, uuid, bigint, text, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_online_order(bigint, bigint, jsonb, public.order_type, uuid, bigint, text, text, bigint) FROM PUBLIC;
