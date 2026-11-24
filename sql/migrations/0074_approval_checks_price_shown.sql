-- 0074_approval_checks_price_shown
--
-- RUNS ON: both
-- WHAT:    approve_online_order takes each line's price_shown (a key of p_lines, read by the server from the waiting
--          row) and, right after placing the line at today's price, refuses the whole order with PRICE_CHANGED when
--          the two differ; a line without it is refused (INVALID_VALUE).
-- WHY:     SHOWN PRICE RULE: the customer is never billed at a price they were not shown. Both servers: in hybrid the
--          local server approves against the local price, the source of truth.
-- MATCHES: sql/rpc/approve_online_order.sql, sql/RULES.md SHOWN PRICE RULE

-- rpc/approve_online_order.sql
CREATE OR REPLACE FUNCTION public.approve_online_order(p_id_business bigint, p_id_staff bigint, p_lines jsonb, p_order_type public.order_type,
  p_id_customer uuid, p_id_reservation bigint, p_delivery_phone text, p_delivery_address text,
  p_id_reservation_gift_receiver bigint)
RETURNS jsonb
LANGUAGE plpgsql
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
   WHERE ro.id_business = p_id_business
     AND ro.id_reservation_order_pending IN (SELECT (x ->> 'id_pending')::bigint FROM pg_catalog.jsonb_array_elements(p_lines) x)
   LIMIT 1;
  IF v_bill IS NULL THEN
    IF p_id_reservation IS NOT NULL THEN
      v_bill := p_id_reservation;
    ELSE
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
