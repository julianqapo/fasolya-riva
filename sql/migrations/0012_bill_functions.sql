-- 0012_bill_functions
--
-- RUNS ON: both
-- WHAT:    The bill functions every business type uses: open a bill, add a line (FEFO / FIFO stock,
--          split over batches), cancel a line, set or remove a discount (bill or invoice), take a
--          payment (change, tip, keep the change), close a bill, cancel a payment, pay back a debt;
--          and their internal helpers. Granted functions are SECURITY DEFINER owned by fasolya_api
--          and granted to authenticated; internal ones are never granted.
-- WHY:     Logins cannot write any table (RPC ONLY RULE); every action is one function in one transaction.
-- MATCHES: sql/rpc/<name>.sql for each function below.

-- rpc/fn_has_permission.sql
CREATE FUNCTION public.fn_has_permission(p_id_business bigint, p_id_staff bigint, p_code text)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.staff s WHERE s.id_business = p_id_business AND s.id = p_id_staff AND s.is_admin)
      OR EXISTS (SELECT 1 FROM public.access_permission ap JOIN public.access_list al ON al.id = ap.id_access_list
                  WHERE ap.id_business = p_id_business AND ap.id_staff = p_id_staff AND al.code = p_code AND ap.is_active)
$$;
ALTER FUNCTION public.fn_has_permission(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_has_permission(bigint, bigint, text) FROM PUBLIC;

-- rpc/fn_take_payment.sql
CREATE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount bigint,
  p_id_currency bigint, p_payment_method public.payment_method, p_change_amount bigint, p_change_id_currency bigint,
  p_tip_amount bigint, p_keep_change boolean, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  r public.reservation%ROWTYPE; v_pay bigint := p_amount; v_tip bigint := COALESCE(p_tip_amount, 0);
  v_change bigint := COALESCE(p_change_amount, 0); v_left bigint; v_rate numeric; v_pdec integer; v_bdec integer;
  v_pay_id bigint; v_change_id bigint; v_tip_id bigint;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR v_change < 0 OR v_tip < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0, change and tip 0 or more', 'reservation', p_id_reservation);
  END IF;
  IF p_payment_method IS NULL OR (COALESCE(p_keep_change, false) AND (v_change > 0 OR v_tip > 0)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method, and either keep the change or give change / a tip', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;

  IF COALESCE(p_keep_change, false) THEN
    v_left := r.final_total - r.paid;
    IF v_left <= 0 THEN
      v_pay := 0; v_tip := p_amount;
    ELSE
      v_rate := public.fn_current_rate(p_id_business, p_id_currency);
      SELECT ci.decimal_places, cb.decimal_places INTO v_pdec, v_bdec
        FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
       WHERE ci.id_business = p_id_business AND ci.id = p_id_currency;
      IF public.fn_to_base(p_amount, v_rate, v_pdec, v_bdec) > v_left THEN
        -- the smallest amount in this currency that covers what is left; the rest is the tip
        v_pay := pg_catalog.ceil(v_left::numeric / (v_rate * pg_catalog.power(10::numeric, (v_bdec - v_pdec)::numeric)))::bigint;
        WHILE v_pay > 1 AND public.fn_to_base(v_pay - 1, v_rate, v_pdec, v_bdec) >= v_left LOOP v_pay := v_pay - 1; END LOOP;
        WHILE public.fn_to_base(v_pay, v_rate, v_pdec, v_bdec) < v_left LOOP v_pay := v_pay + 1; END LOOP;
        v_pay := LEAST(v_pay, p_amount);
        v_tip := p_amount - v_pay;
      END IF;
    END IF;
  ELSIF v_change > 0 AND COALESCE(p_change_id_currency, p_id_currency) = p_id_currency THEN
    v_pay := p_amount - v_change;
    v_change := 0;
    IF v_pay <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF v_pay > 0 THEN
    IF r.is_discharged THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'payment', p_payment_method, v_pay, 0, p_id_staff, p_note)
    RETURNING id INTO v_pay_id;
  END IF;
  IF v_change > 0 THEN
    PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = p_change_id_currency AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_change_id_currency), 'currency', p_change_id_currency);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_change_id_currency, 1, 'refund', 'cash', true, v_pay_id, -v_change, 0, p_id_staff, 'change')
    RETURNING id INTO v_change_id;
  END IF;
  IF v_tip > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'tip', p_payment_method, v_tip, 0, p_id_staff, p_note)
    RETURNING id INTO v_tip_id;
  END IF;
  RETURN pg_catalog.jsonb_build_object('payment', v_pay_id, 'change', v_change_id, 'tip', v_tip_id);
END
$$;
ALTER FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text) FROM PUBLIC;

-- rpc/fn_place_order_line.sql
CREATE FUNCTION public.fn_place_order_line(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint,
  p_id_product bigint, p_quantity numeric, p_note text, p_customer_number integer,
  p_id_reservation_order_pending bigint, p_id_customer uuid, p_id_reservation_gift_receiver bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_line bigint; v_closed boolean; p public.product%ROWTYPE; v_price bigint; v_cost bigint; v_prep bigint;
  v_avail numeric; v_need numeric; v_take numeric; v_parent bigint; b record;
BEGIN
  IF p_id_reservation_order_pending IS NOT NULL THEN
    SELECT id INTO v_line FROM public.reservation_order
     WHERE id_business = p_id_business AND id_reservation_order_pending = p_id_reservation_order_pending;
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
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0', 'product', p_id_product);
  END IF;
  SELECT * INTO p FROM public.product WHERE id_business = p_id_business AND id = p_id_product;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;

  IF NOT p.is_prepared THEN
    -- LOCK BEFORE READ: the batches first, so two sales of the last can queue behind each other.
    PERFORM 1 FROM public.product_finish WHERE id_business = p_id_business AND id_product = p_id_product AND item_left > 0
      ORDER BY id FOR UPDATE;
  END IF;
  SELECT * INTO p FROM public.product WHERE id_business = p_id_business AND id = p_id_product FOR SHARE;
  IF p.is_deleted OR NOT p.is_active THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold now', p_id_product), 'product', p_id_product);
  END IF;
  SELECT price INTO v_price FROM public.product_price WHERE id_business = p_id_business AND id_product = p_id_product FOR SHARE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('PRICE_MISSING', pg_catalog.format('product %s has no price', p_id_product), 'product', p_id_product);
  END IF;

  IF p.is_prepared THEN
    SELECT id, cost INTO v_prep, v_cost FROM public.product_prep WHERE id_business = p_id_business AND id_product = p_id_product;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('COST_MISSING', pg_catalog.format('prepared product %s has no cost', p_id_product), 'product', p_id_product);
    END IF;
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

-- rpc/discharge_reservation.sql
CREATE FUNCTION public.discharge_reservation(p_id_business bigint, p_id_reservation bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  UPDATE public.reservation SET is_discharged = true, discharged_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_reservation AND NOT is_discharged;
  UPDATE public.reservation_order SET is_done = true, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND NOT is_deleted AND NOT is_done;
END
$$;
ALTER FUNCTION public.discharge_reservation(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.discharge_reservation(bigint, bigint) FROM PUBLIC;

-- rpc/open_bill.sql
CREATE FUNCTION public.open_bill(p_id_place bigint, p_order_type public.order_type)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_place public.place%ROWTYPE; v_bill bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  IF p_order_type IS NULL OR p_order_type = 'delivery' OR (p_order_type = 'takeaway' AND p_id_place IS NOT NULL) THEN
    PERFORM public.fn_raise('ORDER_TYPE_NOT_ALLOWED', 'staff open on-site or takeaway bills; a takeaway has no place', 'reservation', NULL);
  END IF;
  IF p_id_place IS NOT NULL THEN
    SELECT * INTO v_place FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place FOR SHARE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('place %s not found', p_id_place), 'place', p_id_place);
    END IF;
    IF v_place.is_deleted OR v_place.status = 'not_available' THEN
      PERFORM public.fn_raise('PLACE_UNAVAILABLE', pg_catalog.format('place %s cannot be used', p_id_place), 'place', p_id_place);
    END IF;
    INSERT INTO public.reservation (id_business, order_type, id_place) VALUES (l.o_id_business, p_order_type, p_id_place)
    ON CONFLICT (id_business, id_place) WHERE NOT is_discharged AND id_place IS NOT NULL DO NOTHING
    RETURNING id INTO v_bill;
    IF v_bill IS NULL THEN
      SELECT id INTO v_bill FROM public.reservation
       WHERE id_business = l.o_id_business AND id_place = p_id_place AND NOT is_discharged;
      RETURN pg_catalog.jsonb_build_object('id_reservation', v_bill, 'already_open', true);
    END IF;
  ELSE
    INSERT INTO public.reservation (id_business, order_type) VALUES (l.o_id_business, p_order_type) RETURNING id INTO v_bill;
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', v_bill, 'insert',
    pg_catalog.jsonb_build_object('id_place', p_id_place, 'order_type', p_order_type), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_reservation', v_bill, 'already_open', false);
END
$$;
ALTER FUNCTION public.open_bill(bigint, public.order_type) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.open_bill(bigint, public.order_type) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.open_bill(bigint, public.order_type) TO authenticated;

-- rpc/place_order_line.sql
CREATE FUNCTION public.place_order_line(p_request_key uuid, p_id_reservation bigint, p_id_product bigint, p_quantity numeric,
  p_note text DEFAULT NULL, p_customer_number integer DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_line bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'place_order_line',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'p', p_id_product, 'q', p_quantity, 'n', p_note, 'c', p_customer_number));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  v_line := public.fn_place_order_line(l.o_id_business, l.o_id_staff, p_id_reservation, p_id_product, p_quantity, p_note,
    p_customer_number, NULL, NULL, NULL);
  PERFORM public.fn_log(l.o_id_business, 'reservation_order', v_line, 'insert',
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'id_product', p_id_product, 'quantity', p_quantity), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_reservation_order', v_line));
END
$$;
ALTER FUNCTION public.place_order_line(uuid, bigint, bigint, numeric, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.place_order_line(uuid, bigint, bigint, numeric, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.place_order_line(uuid, bigint, bigint, numeric, text, integer) TO authenticated;

-- rpc/cancel_order_line.sql
CREATE FUNCTION public.cancel_order_line(p_id_reservation_order bigint, p_is_wasted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_bill bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_order_line');
  SELECT id_reservation INTO v_bill FROM public.reservation_order WHERE id_business = l.o_id_business AND id = p_id_reservation_order;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('order line %s not found', p_id_reservation_order), 'reservation_order', p_id_reservation_order);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  UPDATE public.reservation_order
     SET is_deleted = true, is_wasted = COALESCE(p_is_wasted, false), deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_reservation_order AND is_deleted = false;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('LINE_ALREADY_CANCELLED', pg_catalog.format('order line %s is already cancelled', p_id_reservation_order),
      'reservation_order', p_id_reservation_order);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation_order', p_id_reservation_order, 'update',
    pg_catalog.jsonb_build_object('is_deleted', pg_catalog.jsonb_build_object('old_value', false, 'new_value', true),
                                  'is_wasted', COALESCE(p_is_wasted, false)), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_reservation_order', p_id_reservation_order);
END
$$;
ALTER FUNCTION public.cancel_order_line(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_order_line(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_order_line(bigint, boolean) TO authenticated;

-- rpc/set_discount.sql
CREATE FUNCTION public.set_discount(p_id_reservation bigint, p_id_invoice bigint, p_type public.discount_type, p_value bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_paid bigint; v_final bigint;
BEGIN
  IF (p_id_reservation IS NULL) = (p_id_invoice IS NULL) OR p_type IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'give exactly one bill or invoice, and a type', NULL, NULL);
  END IF;
  SELECT * INTO l FROM public.fn_staff_login(CASE WHEN p_id_reservation IS NOT NULL THEN 'give_discount' ELSE 'receive_stock' END);
  IF p_value IS NULL OR p_value <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'a discount must be more than 0', NULL, NULL);
  END IF;
  IF p_type = 'percent' AND p_value > 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a percent discount is 1 to 100', NULL, NULL);
  END IF;
  IF p_id_reservation IS NOT NULL THEN
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
    VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, p_type, p_value)
    ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = EXCLUDED.type, value = EXCLUDED.value, id_staff = EXCLUDED.id_staff
    RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'reservation_discount', v_id, 'update',
      pg_catalog.jsonb_build_object('type', p_type, 'value', p_value, 'id_reservation', p_id_reservation), l.o_id_staff, NULL);
  ELSE
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
    INSERT INTO public.invoice_discount (id_business, id_invoice, type, value)
    VALUES (l.o_id_business, p_id_invoice, p_type, p_value)
    ON CONFLICT (id_business, id_invoice) DO UPDATE SET type = EXCLUDED.type, value = EXCLUDED.value
    RETURNING id INTO v_id;
    SELECT amount_paid, final_total INTO v_paid, v_final FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
    IF v_paid > v_final THEN
      PERFORM public.fn_raise('OVERPAY', pg_catalog.format('invoice %s would be paid %s on a total of %s; record the supplier''s refund first',
        p_id_invoice, v_paid, v_final), 'invoice', p_id_invoice);
    END IF;
    PERFORM public.fn_log(l.o_id_business, 'invoice_discount', v_id, 'update',
      pg_catalog.jsonb_build_object('type', p_type, 'value', p_value, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_discount(bigint, bigint, public.discount_type, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, bigint) TO authenticated;

-- rpc/remove_discount.sql
CREATE FUNCTION public.remove_discount(p_id_reservation bigint, p_id_invoice bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_closed boolean; v_id bigint;
BEGIN
  IF (p_id_reservation IS NULL) = (p_id_invoice IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'give exactly one bill or invoice', NULL, NULL);
  END IF;
  SELECT * INTO l FROM public.fn_staff_login(CASE WHEN p_id_reservation IS NOT NULL THEN 'give_discount' ELSE 'receive_stock' END);
  IF p_id_reservation IS NOT NULL THEN
    SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    IF v_closed THEN
      PERFORM public.fn_raise('BILL_CLOSED', 'a closed bill''s discount changes only through refund_bill', 'reservation', p_id_reservation);
    END IF;
    DELETE FROM public.reservation_discount WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation RETURNING id INTO v_id;
    IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this bill has no discount', 'reservation', p_id_reservation); END IF;
    PERFORM public.fn_log(l.o_id_business, 'reservation_discount', v_id, 'delete', pg_catalog.jsonb_build_object('id_reservation', p_id_reservation), l.o_id_staff, NULL);
  ELSE
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
    DELETE FROM public.invoice_discount WHERE id_business = l.o_id_business AND id_invoice = p_id_invoice RETURNING id INTO v_id;
    IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this invoice has no discount', 'invoice', p_id_invoice); END IF;
    PERFORM public.fn_log(l.o_id_business, 'invoice_discount', v_id, 'delete', pg_catalog.jsonb_build_object('id_invoice', p_id_invoice), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('removed', true);
END
$$;
ALTER FUNCTION public.remove_discount(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_discount(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_discount(bigint, bigint) TO authenticated;

-- rpc/record_payment.sql
CREATE FUNCTION public.record_payment(p_request_key uuid, p_id_reservation bigint, p_amount bigint, p_id_currency bigint,
  p_payment_method public.payment_method, p_change_amount bigint DEFAULT 0, p_change_id_currency bigint DEFAULT NULL,
  p_tip_amount bigint DEFAULT 0, p_keep_change boolean DEFAULT false, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_res jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  v_res := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency, p_payment_method,
    p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('payment', v_res, 'amount', p_amount, 'id_currency', p_id_currency), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_res);
END
$$;
ALTER FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text) TO authenticated;

-- rpc/close_bill.sql
CREATE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount bigint DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount bigint DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount bigint DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; r public.reservation%ROWTYPE; v_left bigint; v_base bigint; v_settled jsonb := '{}'::jsonb;
  c public.business_customer%ROWTYPE; t public.customer_order_tracking%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'close_bill', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'w', p_settle_way, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'bc', p_id_business_customer, 'rm', p_refund_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF r.is_discharged THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is already closed', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  v_left := r.final_total - r.paid;

  IF v_left > 0 THEN
    IF p_settle_way = 'payment' THEN
      v_settled := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency,
        p_payment_method, p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note);
    ELSIF p_settle_way = 'debt' THEN
      SELECT * INTO c FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
      IF NOT FOUND THEN
        PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
      END IF;
      IF NOT c.is_active OR c.is_deleted THEN
        PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', c.id), 'business_customer', c.id);
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
        amount_in_base_currency, id_business_customer, id_staff, note)
      VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt', v_left, 0, c.id, l.o_id_staff, p_note);
      v_settled := pg_catalog.jsonb_build_object('debt', v_left, 'id_business_customer', c.id);
    ELSIF p_settle_way = 'write_off' THEN
      IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
        PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
      END IF;
      IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
        PERFORM public.fn_raise('NOTE_REQUIRED', 'a write-off needs a note saying why', 'reservation', p_id_reservation);
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
        amount_in_base_currency, id_staff, note)
      VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'write_off', v_left, 0, l.o_id_staff, p_note);
      v_settled := pg_catalog.jsonb_build_object('write_off', v_left);
    ELSE
      PERFORM public.fn_raise('INVALID_VALUE', 'choose how the rest is settled: payment, debt or write_off', 'reservation', p_id_reservation);
    END IF;
  ELSIF v_left < 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'refund', COALESCE(p_refund_method, 'cash'), v_left, 0, l.o_id_staff, 'paid above the total');
    v_settled := pg_catalog.jsonb_build_object('refund', -v_left);
  END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.paid <> r.final_total THEN
    PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: total %s, settled %s', r.id, r.final_total, r.paid), 'reservation', r.id);
  END IF;

  SELECT * INTO t FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation FOR UPDATE;
  IF FOUND THEN
    IF t.status = 'preparing' THEN
      PERFORM public.fn_raise('ORDER_NOT_READY', 'the order is still being prepared', 'customer_order_tracking', t.id);
    ELSIF t.status = 'done' AND t.order_type = 'takeaway' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'picked_up');
    ELSIF t.status = 'done' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'shipping');
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    ELSIF t.status = 'shipping' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    END IF;
  END IF;

  PERFORM public.discharge_reservation(l.o_id_business, p_id_reservation);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'is_discharged', pg_catalog.jsonb_build_object('old_value', false, 'new_value', true), 'settled', v_settled), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'settled', v_settled));
END
$$;
ALTER FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text) TO authenticated;

-- rpc/cancel_transaction.sql
CREATE FUNCTION public.cancel_transaction(p_id_transaction bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.reservation_transaction%ROWTYPE; v_ids jsonb := '[]'::jsonb; v_id bigint; ch record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_payment');
  SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('payment %s not found', p_id_transaction), 'reservation_transaction', p_id_transaction);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'reservation_transaction', o.id);
  END IF;
  IF o.is_change THEN
    PERFORM public.fn_raise('CHANGE_LINKED', 'change is cancelled only with its payment', 'reservation_transaction', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
  END IF;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
    amount_in_base_currency, id_reversed_transaction, note)
  VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note)
  RETURNING id INTO v_id;
  v_ids := v_ids || pg_catalog.to_jsonb(v_id);
  FOR ch IN SELECT c.* FROM public.reservation_transaction c
             WHERE c.id_business = l.o_id_business AND c.id_payment_transaction = o.id AND c.is_change
               AND c.id_reversed_transaction IS NULL
               AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                                WHERE x.id_business = c.id_business AND x.id_reversed_transaction = c.id)
  LOOP
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_reversed_transaction, note)
    VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, ch.type, -ch.amount, 0, ch.id, p_note)
    RETURNING id INTO v_id;
    v_ids := v_ids || pg_catalog.to_jsonb(v_id);
  END LOOP;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'insert',
    pg_catalog.jsonb_build_object('cancelled', v_ids, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('cancelled', v_ids);
END
$$;
ALTER FUNCTION public.cancel_transaction(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_transaction(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_transaction(bigint, text) TO authenticated;

-- rpc/record_debt_payment.sql
CREATE FUNCTION public.record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount bigint,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_debt_payment', pg_catalog.jsonb_build_object(
    'bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0', 'business_customer', p_id_business_customer);
  END IF;
  IF p_payment_method IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method', 'business_customer', p_id_business_customer);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, p_id_currency, 1, 'debt_payment', p_payment_method, p_amount, 0, p_id_business_customer,
    l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_payment', 'amount', p_amount, 'id_currency', p_id_currency, 'id_business_customer', p_id_business_customer), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_debt_payment(uuid, bigint, bigint, bigint, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, bigint, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, bigint, bigint, public.payment_method, text) TO authenticated;
