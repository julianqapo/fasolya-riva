-- 0039_numbers_must_be_real
--
-- RUNS ON: both
-- WHAT:    Every numeric column of group 1 refuses NaN and ±Infinity (CHECK *_finite), and every function that takes a
--          quantity or a rate refuses them first with its own error code: fn_place_order_line, fn_record_movement,
--          receive_stock, correct_batch, set_exchange_rate.
-- WHY:     REQUEST VALIDATION RULE (owner, 2026-11-22: the database validates every input). Postgres orders NaN above
--          every number, so "quantity <= 0" let it through. Example: a staff member records damage of NaN cans; the
--          stock becomes NaN, and NaN counts as "enough", so 50,000 cans then sell from 10. Found by
--          sql_test/attack/05_input_abuse.sql (G01).
-- MATCHES: the *_finite CHECKs in sql/tables/ (add_take_money, exchange_rate, exchange_rate_history, expenditure, invoice,
--          invoice_transaction, product, product_finish, product_finish_movement, reservation_order,
--          reservation_transaction); sql/rpc/fn_place_order_line.sql, fn_record_movement.sql, receive_stock.sql,
--          correct_batch.sql, set_exchange_rate.sql

ALTER TABLE public.add_take_money ADD CONSTRAINT add_take_money_exchange_rate_finite CHECK (exchange_rate <> 'NaN'::numeric AND exchange_rate <> 'Infinity'::numeric AND exchange_rate <> '-Infinity'::numeric);
ALTER TABLE public.exchange_rate ADD CONSTRAINT exchange_rate_rate_finite CHECK (rate <> 'NaN'::numeric AND rate <> 'Infinity'::numeric AND rate <> '-Infinity'::numeric);
ALTER TABLE public.exchange_rate_history ADD CONSTRAINT exchange_rate_history_rate_finite CHECK (rate <> 'NaN'::numeric AND rate <> 'Infinity'::numeric AND rate <> '-Infinity'::numeric);
ALTER TABLE public.expenditure ADD CONSTRAINT expenditure_exchange_rate_finite CHECK (exchange_rate <> 'NaN'::numeric AND exchange_rate <> 'Infinity'::numeric AND exchange_rate <> '-Infinity'::numeric);
ALTER TABLE public.invoice ADD CONSTRAINT invoice_exchange_rate_finite CHECK (exchange_rate <> 'NaN'::numeric AND exchange_rate <> 'Infinity'::numeric AND exchange_rate <> '-Infinity'::numeric);
ALTER TABLE public.invoice_transaction ADD CONSTRAINT invoice_transaction_exchange_rate_finite CHECK (exchange_rate <> 'NaN'::numeric AND exchange_rate <> 'Infinity'::numeric AND exchange_rate <> '-Infinity'::numeric);
ALTER TABLE public.product ADD CONSTRAINT product_item_left_finite CHECK (item_left <> 'NaN'::numeric AND item_left <> 'Infinity'::numeric AND item_left <> '-Infinity'::numeric);
ALTER TABLE public.product_finish ADD CONSTRAINT product_finish_quantity_finite CHECK (quantity <> 'NaN'::numeric AND quantity <> 'Infinity'::numeric AND quantity <> '-Infinity'::numeric);
ALTER TABLE public.product_finish ADD CONSTRAINT product_finish_item_left_finite CHECK (item_left <> 'NaN'::numeric AND item_left <> 'Infinity'::numeric AND item_left <> '-Infinity'::numeric);
ALTER TABLE public.product_finish_movement ADD CONSTRAINT product_finish_movement_quantity_finite CHECK (quantity <> 'NaN'::numeric AND quantity <> 'Infinity'::numeric AND quantity <> '-Infinity'::numeric);
ALTER TABLE public.reservation_order ADD CONSTRAINT reservation_order_quantity_finite CHECK (quantity <> 'NaN'::numeric AND quantity <> 'Infinity'::numeric AND quantity <> '-Infinity'::numeric);
ALTER TABLE public.reservation_transaction ADD CONSTRAINT reservation_transaction_exchange_rate_finite CHECK (exchange_rate <> 'NaN'::numeric AND exchange_rate <> 'Infinity'::numeric AND exchange_rate <> '-Infinity'::numeric);

CREATE OR REPLACE FUNCTION public.fn_place_order_line(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint,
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
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN orders above every number, so "<= 0" alone lets it through)
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') THEN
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

CREATE OR REPLACE FUNCTION public.fn_record_movement(p_function text, p_type public.movement_type, p_request_key uuid, p_id_product_finish bigint,
  p_quantity numeric, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; b public.product_finish%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, p_function,
    pg_catalog.jsonb_build_object('b', p_id_product_finish, 'q', p_quantity));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN orders above every number, so "<= 0" alone lets it through)
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0', 'product_finish', p_id_product_finish);
  END IF;
  IF p_type = 'returned_to_supplier' AND b.source <> 'purchase' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'only a purchased batch can go back to its supplier', 'product_finish', p_id_product_finish);
  END IF;
  INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_staff, note)
  VALUES (l.o_id_business, p_id_product_finish, p_type, p_quantity, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish_movement', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', p_type, 'id_product_finish', p_id_product_finish, 'quantity', p_quantity), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;

CREATE OR REPLACE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_cost bigint, p_source public.batch_source,
  p_id_invoice bigint DEFAULT NULL, p_expiry_date date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; p public.product%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'receive_stock', pg_catalog.jsonb_build_object(
    'p', p_id_product, 'q', p_quantity, 'c', p_cost, 's', p_source, 'i', p_id_invoice, 'e', p_expiry_date));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO p FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product FOR SHARE;
  IF NOT FOUND OR p.is_deleted THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF p.is_prepared THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_cost IS NULL OR p_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and cost 0 or more', 'product', p_id_product);
  END IF;
  IF p_source IS NULL OR (p_source = 'purchase') <> (p_id_invoice IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a purchase needs its invoice; in-house production has none', 'product', p_id_product);
  END IF;
  IF p_id_invoice IS NOT NULL THEN
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
  END IF;
  INSERT INTO public.product_finish (id_business, id_product, source, id_invoice, quantity, item_left, cost, cost_base, expiry_date)
  VALUES (l.o_id_business, p_id_product, p_source, p_id_invoice, p_quantity, 0, p_cost, 0, p_expiry_date)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_product', p_id_product, 'quantity', p_quantity, 'cost', p_cost, 'source', p_source, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_product_finish', v_id));
END
$$;

CREATE OR REPLACE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_cost bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_moved numeric; v_paid bigint; v_final bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT pg_catalog.array_agg(DISTINCT id_reservation ORDER BY id_reservation) INTO v_bills FROM public.reservation_order
   WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (COALESCE(v_bills, '{}')) ORDER BY id FOR UPDATE;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish
               AND NOT (id_reservation = ANY (COALESCE(v_bills, '{}')))) THEN
    PERFORM public.fn_raise('BATCH_BUSY', 'a sale used this batch at the same moment; try again', 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_cost IS NULL OR p_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and cost 0 or more', 'product_finish', p_id_product_finish);
  END IF;
  v_moved := COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                        WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish), 0);
  IF p_quantity < v_moved THEN
    PERFORM public.fn_raise('BATCH_TOO_SMALL', pg_catalog.format('%s already left this batch', v_moved), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM pg_catalog.set_config('app.correct_batch', 'on', true);
  UPDATE public.product_finish SET quantity = p_quantity, cost = p_cost WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF b.id_invoice IS NOT NULL THEN
    SELECT amount_paid, final_total INTO v_paid, v_final FROM public.invoice WHERE id_business = l.o_id_business AND id = b.id_invoice;
    IF v_paid > v_final THEN
      PERFORM public.fn_raise('OVERPAY', 'the invoice would be paid more than its new total; record the supplier''s refund first',
        'invoice', b.id_invoice);
    END IF;
  END IF;
  UPDATE public.reservation_order ro SET price_buy = pf.cost_base, updated_at = pg_catalog.now()
    FROM public.product_finish pf
   WHERE ro.id_business = l.o_id_business AND ro.id_product_finish = p_id_product_finish
     AND pf.id_business = ro.id_business AND pf.id = ro.id_product_finish AND ro.price_buy <> pf.cost_base;
  PERFORM pg_catalog.set_config('app.correct_batch', 'off', true);
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'update', pg_catalog.jsonb_build_object(
    'quantity', pg_catalog.jsonb_build_object('old_value', b.quantity, 'new_value', p_quantity),
    'cost', pg_catalog.jsonb_build_object('old_value', b.cost, 'new_value', p_cost), 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_product_finish', p_id_product_finish);
END
$$;

CREATE OR REPLACE FUNCTION public.set_exchange_rate(p_id_currency bigint, p_rate numeric, p_direction text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_base bigint; v_rate numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND NOT is_base;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'a currency other than the base is needed', 'currency', p_id_currency); END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_rate IS NULL OR NOT (p_rate > 0 AND p_rate < 'Infinity') OR p_direction NOT IN ('base_per_unit', 'units_per_base') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a rate above 0, typed as base_per_unit or units_per_base', 'currency', p_id_currency);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  v_rate := CASE p_direction WHEN 'base_per_unit' THEN p_rate ELSE pg_catalog.round(1 / p_rate, 15) END;
  IF v_rate <= 0 THEN PERFORM public.fn_raise('INVALID_VALUE', 'this rate is too small to save', 'currency', p_id_currency); END IF;
  PERFORM 1 FROM public.exchange_rate WHERE id_business = l.o_id_business AND id_currency_from = p_id_currency AND id_currency_to = v_base FOR UPDATE;
  INSERT INTO public.exchange_rate (id_business, id_currency_from, id_currency_to, rate, updated_by_staff, updated_at)
  VALUES (l.o_id_business, p_id_currency, v_base, v_rate, l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business, id_currency_from, id_currency_to)
  DO UPDATE SET rate = EXCLUDED.rate, updated_by_staff = EXCLUDED.updated_by_staff, updated_at = EXCLUDED.updated_at
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'exchange_rate', v_id, 'update', pg_catalog.jsonb_build_object('id_currency', p_id_currency, 'rate', v_rate), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
