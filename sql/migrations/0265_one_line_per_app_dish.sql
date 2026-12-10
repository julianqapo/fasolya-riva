-- 0265_one_line_per_app_dish
--
-- RUNS ON: both
-- WHAT:    fn_place_order_line and approve_online_order count a line made for an app dish (id_reservation_order_pending),
--          even one staff cancelled since, as that dish already placed: nothing is added for it, and its bill is reused.
--          approve_online_order no longer looks for "the order's own bill its lines were taken off" (0218).
-- WHY:     The shop PC's APPROVAL CHECK puts a dish the cloud approved on the bill when it finds no line for it. A cancelled
--          line counted as none, so a dish staff took off came back on the bill and printed again. Example: staff take Sara's
--          burger off table 4's bill; at the next check it was on the bill again and the kitchen cooked it. Replaces the ORDER
--          SENT AGAIN RULE (0218): since 2026-12-07 a dish goes on a bill only once the cloud approved it, and an approved dish
--          is never sent again.
-- SAFE:    Only the functions change, same inputs and outputs. A dish with no line at all is placed exactly as before.
-- MATCHES: sql/rpc/fn_place_order_line.sql; sql/rpc/approve_online_order.sql; sql/RULES.md ONE LINE PER APP DISH
-- rpc/fn_place_order_line.sql
CREATE OR REPLACE FUNCTION public.fn_place_order_line(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint,
  p_id_product bigint, p_quantity numeric, p_note text, p_customer_number integer,
  p_id_reservation_order_pending bigint, p_id_customer uuid, p_id_reservation_gift_receiver bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_line bigint; v_closed boolean; p public.product%ROWTYPE; v_price numeric; v_cost numeric; v_prep bigint;
  v_avail numeric; v_need numeric; v_take numeric; v_parent bigint; b record;
BEGIN
  -- an app dish goes on a bill once: a line made for it, even one staff cancelled since, means it was placed (0265). Why: the
  -- shop PC puts a dish the cloud approved on the bill when it finds no line for it; a cancelled one counted as none, so it
  -- came back. Example: staff take Sara's burger off table 4's bill; the next check added it again and the kitchen cooked it.
  IF p_id_reservation_order_pending IS NOT NULL THEN
    SELECT id INTO v_line FROM public.reservation_order
     WHERE id_business = p_id_business AND id_reservation_order_pending = p_id_reservation_order_pending
     ORDER BY is_deleted, id DESC LIMIT 1;
    IF FOUND THEN RETURN v_line; END IF;
  END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF v_closed THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('cannot add order line to discharged reservation %s.%s', p_id_business, p_id_reservation),
      'reservation', p_id_reservation);
  END IF;
  IF p_id_reservation_gift_receiver IS NOT NULL THEN
    SELECT is_discharged INTO v_closed FROM public.reservation
     WHERE id_business = p_id_business AND id = p_id_reservation_gift_receiver FOR UPDATE;
    IF NOT FOUND OR v_closed THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('the gift receiver''s bill %s is closed', p_id_reservation_gift_receiver),
        'reservation', p_id_reservation_gift_receiver);
    END IF;
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN orders above every number, so "<= 0" alone lets it through)
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  -- product before any batch, so two sales queue and a delivery cannot add a batch in the middle of one
  SELECT * INTO p FROM public.product WHERE id_business = p_id_business AND id = p_id_product FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF NOT p.is_prepared THEN
    PERFORM 1 FROM public.product_finish WHERE id_business = p_id_business AND id_product = p_id_product AND item_left > 0
      ORDER BY id FOR UPDATE;
  END IF;
  IF p.is_deleted OR NOT p.is_active THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold now', p_id_product), 'product', p_id_product);
  END IF;
  SELECT price INTO v_price FROM public.product_price WHERE id_business = p_id_business AND id_product = p_id_product FOR SHARE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('PRICE_MISSING', pg_catalog.format('product %s has no price', p_id_product), 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_amount(pg_catalog.round(p_quantity * v_price, 3), 'product', p_id_product);   -- the line's value (NUMBER LIMIT RULE, 0144)

  IF p.is_prepared THEN
    SELECT id, cost INTO v_prep, v_cost FROM public.product_prep WHERE id_business = p_id_business AND id_product = p_id_product;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('COST_MISSING', pg_catalog.format('prepared product %s has no cost', p_id_product), 'product', p_id_product);
    END IF;
    PERFORM public.fn_check_amount(pg_catalog.round(p_quantity * v_cost, 3), 'product', p_id_product);
    INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note,
      customer_number, id_staff, id_customer, id_product_prep, id_menu, id_reservation_order_pending, id_reservation_gift_receiver)
    VALUES (p_id_business, p_id_reservation, p_id_product, p_quantity, v_cost, v_price, p_note, p_customer_number, p_id_staff,
      p_id_customer, v_prep, p.id_menu, p_id_reservation_order_pending, p_id_reservation_gift_receiver)
    RETURNING id INTO v_parent;
    RETURN v_parent;
  END IF;

  v_avail := COALESCE((SELECT SUM(item_left) FROM public.product_finish
                        WHERE id_business = p_id_business AND id_product = p_id_product), 0);
  IF v_avail < p_quantity THEN
    PERFORM public.fn_raise('INSUFFICIENT_STOCK',
      pg_catalog.format('insufficient stock for product %s: requested %s, available %s', p_id_product, p_quantity, v_avail),
      'product', p_id_product);
  END IF;
  v_need := p_quantity;
  FOR b IN SELECT id, item_left, cost_base FROM public.product_finish
            WHERE id_business = p_id_business AND id_product = p_id_product AND item_left > 0
            ORDER BY expiry_date ASC NULLS LAST, created_at ASC, id ASC
  LOOP
    EXIT WHEN v_need <= 0;
    v_take := LEAST(v_need, b.item_left);
    PERFORM public.fn_check_amount(pg_catalog.round(v_take * b.cost_base, 3), 'product_finish', b.id);
    INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note,
      customer_number, id_staff, id_customer, id_product_finish, parent_order_id, is_printed, id_menu,
      id_reservation_order_pending, id_reservation_gift_receiver)
    VALUES (p_id_business, p_id_reservation, p_id_product, v_take, b.cost_base, v_price, p_note, p_customer_number, p_id_staff,
      p_id_customer, b.id, v_parent, v_parent IS NOT NULL, p.id_menu,
      CASE WHEN v_parent IS NULL THEN p_id_reservation_order_pending END, p_id_reservation_gift_receiver)
    RETURNING id INTO v_line;
    INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff)
    VALUES (p_id_business, b.id, 'sold', v_take, v_line, NULL);
    v_parent := COALESCE(v_parent, v_line);
    v_need := v_need - v_take;
  END LOOP;
  RETURN v_parent;
END
$$;
ALTER FUNCTION public.fn_place_order_line(bigint, bigint, bigint, bigint, numeric, text, integer, bigint, uuid, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_place_order_line(bigint, bigint, bigint, bigint, numeric, text, integer, bigint, uuid, bigint) FROM PUBLIC;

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
  -- a dish with a line already, even one staff cancelled (0265): its bill, and fn_place_order_line adds nothing for it
  SELECT ro.id_reservation INTO v_bill FROM public.reservation_order ro
   WHERE ro.id_business = p_id_business
     AND ro.id_reservation_order_pending IN (SELECT (x ->> 'id_pending')::bigint FROM pg_catalog.jsonb_array_elements(p_lines) x)
   ORDER BY ro.is_deleted, ro.id DESC LIMIT 1;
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
    IF (SELECT price_sell FROM public.reservation_order WHERE id_business = p_id_business AND id = v_line) <> (ln ->> 'price_shown')::numeric THEN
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
