-- fn_place_order_line(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_id_product bigint,
--   p_quantity numeric, p_note text, p_customer_number integer, p_id_reservation_order_pending bigint,
--   p_id_customer uuid, p_id_reservation_gift_receiver bigint) RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   The one sale logic (LINE PRICE RULE, FEFO/FIFO, SPLIT-PRINTING RULE): puts a product on a
--            bill with the price and cost read from the database, taking stock from the batches in
--            FEFO / FIFO order and splitting the line over batches. Never creates a bill. Two entry
--            points: send_order (staff, every item of one "Send") and approve_online_order (the last three inputs).
-- INPUTS:    the business and staff (from the caller's login), the bill, the product, the quantity (> 0, in the
--            product's unit), a note, which person at the table; for an approved app line: its pending id,
--            the app customer, and for a gift the wisher's bill
-- OUTPUT:    the id of the parent line
-- TABLES:    reservation (lock), product, product_price, product_prep, product_finish (read, lock),
--            reservation_order and product_finish_movement (insert)
-- LOCKS:     the bill FOR UPDATE (and the gift receiver's bill), then the product FOR UPDATE, then its batches
--            FOR UPDATE in id order, then its price FOR SHARE
-- CHECKS:    an app line already made is returned as it is, even one staff cancelled (repeated approval, the shop PC's
--            APPROVAL CHECK: 0265; replaced 0218, where a cancelled one did not count); bill in this business
--            (NOT_FOUND) and open (BILL_CLOSED); gift receiver's bill open (BILL_CLOSED); quantity > 0
--            (NEGATIVE_VALUE; a fraction is allowed for every unit, including piece, portion and
--            tray — checking a counted item is the business's job, owner 2026-11-24, product.unit);
--            product active (PRODUCT_UNAVAILABLE); a price (PRICE_MISSING); a prepared
--            product has a cost (COST_MISSING); enough stock (INSUFFICIENT_STOCK); a quantity with at most 3 decimals
--            (QUANTITY_DECIMALS) and a line worth at most 10^15 (NUMBER_TOO_BIG): NUMBER LIMIT RULE, 0144
-- CALLED BY: send_order, approve_online_order
-- ACCESS:    internal, never granted. SET search_path = ''. No login may call it with values of its own.
-- ERRORS:    NOT_FOUND, BILL_CLOSED, NEGATIVE_VALUE, PRODUCT_UNAVAILABLE, PRICE_MISSING, COST_MISSING, INSUFFICIENT_STOCK,
--            QUANTITY_DECIMALS, NUMBER_TOO_BIG

CREATE FUNCTION public.fn_place_order_line(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint,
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
