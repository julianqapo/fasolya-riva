-- 0091_undo_waste_and_lock_the_product
--
-- RUNS ON: both
-- WHAT:    Two fixes. (1) cancel_movement may undo a damaged movement even when it points at an
--          order line (a wasted cancel, or units that came back broken). The line stays cancelled.
--          A sold movement is still reversed only by cancelling the line (MOVEMENT_LINKED).
--          (2) Every stock change locks the product FOR UPDATE before any of its batches: a sale,
--          a receive, a correction, a delete, a loss, a return to the supplier, a cancel of a
--          movement, a cancelled line, a customer return, and the nightly fix of a batch.
-- WHY:     (1) A waiter who taps "wasted" by mistake cannot un-cancel the line, and the damage
--          was refused by cancel_movement, so the can stayed out of stock and the next sale
--          counted it a second time. (2) A sale locked only the batches that already had stock.
--          A batch that got stock back in the middle, with a lower id, was then locked by the
--          second sale while the first sale went on to take from it: each held a lock the other
--          needed, and Postgres cancelled one sale.
-- MATCHES: sql/triggers/fn_product_finish_movement_reverse.sql, sql/triggers/fn_reservation_order_soft_delete.sql,
--          sql/rpc/fn_place_order_line.sql, sql/rpc/fn_record_movement.sql, sql/rpc/cancel_movement.sql,
--          sql/rpc/receive_stock.sql, sql/rpc/correct_batch.sql, sql/rpc/delete_unused_batch.sql,
--          sql/rpc/return_items.sql, sql/rpc/fn_reconcile_fix.sql, sql/RULES.md LOCK BEFORE READ RULE,
--          WASTED LINE RULE

-- sql/triggers/fn_product_finish_movement_reverse.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_movement_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.product_finish_movement%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.product_finish_movement WHERE id_business = NEW.id_business AND id = NEW.id_reversed_movement;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('movement %s not found', NEW.id_reversed_movement), 'product_finish_movement', NEW.id_reversed_movement);
  END IF;
  IF o.id_reversed_movement IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('movement %s is itself a reversal', o.id), 'product_finish_movement', o.id);
  END IF;
  -- a sale put back on its own would be in stock and still on the bill. Damage linked to a wasted or
  -- broken line is the opposite: the line already left the bill, and this is the only way to put the units back.
  IF o.type = 'sold' AND pg_catalog.pg_trigger_depth() = 1 THEN
    PERFORM public.fn_raise('MOVEMENT_LINKED',
      pg_catalog.format('movement %s is a sale; cancel the line instead', o.id), 'product_finish_movement', o.id);
  END IF;
  NEW.id_product_finish := o.id_product_finish;
  NEW.type := o.type;
  NEW.quantity := -o.quantity;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_movement_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_movement_reverse() FROM PUBLIC;

-- sql/triggers/fn_reservation_order_soft_delete.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_order_soft_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE m record; v_closed boolean;
BEGIN
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  -- CLOSED BILL RULE (DATABASE IS THE GATE RULE): a line of a closed bill is cancelled only by return_items, whichever
  -- function tries. The balance check alone misses a free line or a bill at 0, whose total does not move.
  PERFORM 1 FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id_product FOR UPDATE;
  IF v_closed AND COALESCE(pg_catalog.current_setting('app.bill_correction', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s.%s is closed: its lines come back only through return_items',
      NEW.id_business, NEW.id_reservation), 'reservation_order', NEW.id);
  END IF;
  IF NEW.parent_order_id IS NOT NULL AND pg_catalog.pg_trigger_depth() = 1 THEN
    PERFORM public.fn_raise('SPLIT_CHILD',
      pg_catalog.format('cannot cancel split child %s.%s on its own; cancel line %s', NEW.id_business, NEW.id, NEW.parent_order_id),
      'reservation_order', NEW.id);
  END IF;
  IF NEW.parent_order_id IS NULL THEN
    UPDATE public.reservation_order
       SET is_deleted = true, is_wasted = NEW.is_wasted, deleted_by_staff = NEW.deleted_by_staff
     WHERE id_business = NEW.id_business AND parent_order_id = NEW.id AND is_deleted = false;
  END IF;
  FOR m IN
    SELECT pm.id, pm.id_product_finish, pm.quantity FROM public.product_finish_movement pm
     WHERE pm.id_business = NEW.id_business AND pm.id_reservation_order = NEW.id AND pm.type = 'sold'
       AND pm.quantity > 0
       AND NOT EXISTS (SELECT 1 FROM public.product_finish_movement r
                        WHERE r.id_business = pm.id_business AND r.id_reversed_movement = pm.id)
  LOOP
    INSERT INTO public.product_finish_movement
      (id_business, id_product_finish, type, quantity, id_staff, id_reversed_movement, id_reservation_order, note)
    VALUES (NEW.id_business, m.id_product_finish, 'sold', -m.quantity, NULL, m.id, NEW.id, 'auto-reversal: order line cancelled');
    IF NEW.is_wasted THEN
      INSERT INTO public.product_finish_movement
        (id_business, id_product_finish, type, quantity, id_staff, id_reservation_order, note)
      VALUES (NEW.id_business, m.id_product_finish, 'damaged', m.quantity, NEW.deleted_by_staff, NEW.id, 'wasted: order line cancelled');
    END IF;
  END LOOP;
  NEW.deleted_at := pg_catalog.now();
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_soft_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_soft_delete() FROM PUBLIC;

-- sql/rpc/fn_place_order_line.sql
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

-- sql/rpc/fn_record_movement.sql
CREATE OR REPLACE FUNCTION public.fn_record_movement(p_function text, p_type public.movement_type, p_request_key uuid, p_id_product_finish bigint,
  p_quantity numeric, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_prod bigint; b public.product_finish%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, p_function,
    pg_catalog.jsonb_build_object('b', p_id_product_finish, 'q', p_quantity));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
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
ALTER FUNCTION public.fn_record_movement(text, public.movement_type, uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_record_movement(text, public.movement_type, uuid, bigint, numeric, text) FROM PUBLIC;

-- sql/rpc/cancel_movement.sql
CREATE OR REPLACE FUNCTION public.cancel_movement(p_id_product_finish_movement bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.product_finish_movement%ROWTYPE; v_id bigint; v_prod bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  SELECT * INTO o FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id = p_id_product_finish_movement;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('movement %s not found', p_id_product_finish_movement),
      'product_finish_movement', p_id_product_finish_movement);
  END IF;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = o.id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', o.id_product_finish), 'product_finish', o.id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  PERFORM 1 FROM public.product_finish WHERE id_business = l.o_id_business AND id = o.id_product_finish FOR UPDATE;
  IF o.id_reversed_movement IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this movement is itself a reversal', 'product_finish_movement', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id_reversed_movement = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this movement is already reversed', 'product_finish_movement', o.id);
  END IF;
  INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_staff, id_reversed_movement, note)
  VALUES (l.o_id_business, o.id_product_finish, o.type, -o.quantity, l.o_id_staff, o.id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish_movement', o.id, 'insert',
    pg_catalog.jsonb_build_object('reversed_by', v_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_movement(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_movement(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_movement(bigint, text) TO authenticated;

-- sql/rpc/receive_stock.sql
CREATE OR REPLACE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost bigint, p_source public.batch_source,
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
    'p', p_id_product, 'q', p_quantity, 'c', p_total_cost, 's', p_source, 'i', p_id_invoice, 'e', p_expiry_date));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO p FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product FOR UPDATE;
  IF NOT FOUND OR p.is_deleted THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF p.is_prepared THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product', p_id_product);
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
  -- cost and cost_base are derived from the total by trg_product_finish_set_cost_base (BATCH TOTAL RULE)
  INSERT INTO public.product_finish (id_business, id_product, source, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
  VALUES (l.o_id_business, p_id_product, p_source, p_id_invoice, p_quantity, 0, p_total_cost, 0, 0, p_expiry_date)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_product', p_id_product, 'quantity', p_quantity, 'total_cost', p_total_cost, 'source', p_source, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_product_finish', v_id));
END
$$;
ALTER FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) TO authenticated;

-- sql/rpc/correct_batch.sql
CREATE OR REPLACE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_total_cost bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_prod bigint; v_moved numeric; v_paid bigint; v_final bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT pg_catalog.array_agg(DISTINCT id_reservation ORDER BY id_reservation) INTO v_bills FROM public.reservation_order
   WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (COALESCE(v_bills, '{}')) ORDER BY id FOR UPDATE;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF FOUND THEN
    PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  END IF;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish
               AND NOT (id_reservation = ANY (COALESCE(v_bills, '{}')))) THEN
    PERFORM public.fn_raise('BATCH_BUSY', 'a sale used this batch at the same moment; try again', 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product_finish', p_id_product_finish);
  END IF;
  v_moved := COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                        WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish), 0);
  IF p_quantity < v_moved THEN
    PERFORM public.fn_raise('BATCH_TOO_SMALL', pg_catalog.format('%s already left this batch', v_moved), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM pg_catalog.set_config('app.correct_batch', 'on', true);
  -- its triggers derive cost and cost_base from the total (BATCH TOTAL RULE) and redo item_left and the invoice
  UPDATE public.product_finish SET quantity = p_quantity, total_cost = p_total_cost WHERE id_business = l.o_id_business AND id = p_id_product_finish;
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
    'total_cost', pg_catalog.jsonb_build_object('old_value', b.total_cost, 'new_value', p_total_cost), 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_product_finish', p_id_product_finish);
END
$$;
ALTER FUNCTION public.correct_batch(bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) TO authenticated;

-- sql/rpc/delete_unused_batch.sql
CREATE OR REPLACE FUNCTION public.delete_unused_batch(p_id_product_finish bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_prod bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  DELETE FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'delete', pg_catalog.jsonb_build_object(
    'id_product', b.id_product, 'quantity', b.quantity, 'total_cost', b.total_cost, 'cost', b.cost, 'id_invoice', b.id_invoice), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('deleted', true);
END
$$;
ALTER FUNCTION public.delete_unused_batch(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_unused_batch(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_unused_batch(bigint) TO authenticated;

-- sql/rpc/return_items.sql
CREATE OR REPLACE FUNCTION public.return_items(p_request_key uuid, p_id_reservation bigint, p_items jsonb, p_back_to_stock boolean,
  p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; it jsonb; v_line bigint; v_qty numeric; v_total numeric; v_keep numeric; v_take numeric;
  row_ record; v_new bigint; v_parent bigint; r public.reservation%ROWTYPE; v_back jsonb;
  v_old_total bigint; v_dsc_old bigint; v_dsc_new bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'return_items',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_items, 'b', p_back_to_stock, 'w', p_refund_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT total INTO v_old_total FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id IN (
     SELECT ro.id_product FROM public.reservation_order ro
      WHERE ro.id_business = l.o_id_business AND ro.id_reservation = p_id_reservation AND ro.parent_order_id IS NULL
        AND ro.id IN (SELECT (e ->> 'id_reservation_order')::bigint FROM pg_catalog.jsonb_array_elements(p_items) e))
   ORDER BY p.id FOR UPDATE;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (its line and discount guards)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  FOR it IN SELECT * FROM pg_catalog.jsonb_array_elements(p_items) LOOP
    v_line := (it ->> 'id_reservation_order')::bigint;
    v_qty := (it ->> 'quantity')::numeric;
    PERFORM 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) ORDER BY id FOR UPDATE;
    SELECT SUM(quantity) INTO v_total FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) AND NOT is_deleted
       AND EXISTS (SELECT 1 FROM public.reservation_order p WHERE p.id_business = l.o_id_business AND p.id = v_line AND p.parent_order_id IS NULL AND NOT p.is_deleted);
    IF v_total IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('line %s not found on this bill', v_line), 'reservation_order', v_line); END IF;
    IF v_qty IS NULL OR v_qty <= 0 OR v_qty > v_total THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s holds %s', v_line, v_total), 'reservation_order', v_line);
    END IF;
    v_keep := v_total - v_qty;
    -- the whole line leaves the bill; its stock goes back (or, for a full return of used goods, stays out as damage)
    UPDATE public.reservation_order SET is_deleted = true, is_wasted = (v_keep = 0 AND NOT COALESCE(p_back_to_stock, true)),
           deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = v_line;
    v_parent := NULL;
    FOR row_ IN SELECT * FROM public.reservation_order WHERE id_business = l.o_id_business AND (id = v_line OR parent_order_id = v_line) ORDER BY id LOOP
      v_take := LEAST(v_keep, row_.quantity);
      IF v_take > 0 THEN   -- the kept units go back on the bill from the same batch, at that batch's own cost
        INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note, customer_number,
          id_staff, id_customer, id_product_prep, id_product_finish, parent_order_id, is_printed, id_menu, id_reservation_gift_receiver)
        VALUES (l.o_id_business, p_id_reservation, row_.id_product, v_take, row_.price_buy, row_.price_sell, row_.note, row_.customer_number,
          row_.id_staff, row_.id_customer, row_.id_product_prep, row_.id_product_finish, v_parent, true, row_.id_menu, row_.id_reservation_gift_receiver)
        RETURNING id INTO v_new;
        v_parent := COALESCE(v_parent, v_new);
        IF row_.id_product_finish IS NOT NULL THEN
          INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order)
          VALUES (l.o_id_business, row_.id_product_finish, 'sold', v_take, v_new);
        END IF;
        v_keep := v_keep - v_take;
      END IF;
      IF v_qty < v_total AND NOT COALESCE(p_back_to_stock, true) AND row_.id_product_finish IS NOT NULL AND row_.quantity - v_take > 0 THEN
        INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff, note)
        VALUES (l.o_id_business, row_.id_product_finish, 'damaged', row_.quantity - v_take, row_.id, l.o_id_staff, 'returned used or broken');
      END IF;
    END LOOP;
  END LOOP;
  -- RETURN DISCOUNT RULE: a fixed discount was given for the items bought together, so it shrinks by the bill's share
  -- (at least 1, the table refuses 0); a bill that is now 0 keeps it, it is 0 either way. A percent discount already shrinks.
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.total > 0 AND r.total < v_old_total THEN
    SELECT value INTO v_dsc_old FROM public.reservation_discount
     WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation AND type = 'amount';
    IF FOUND THEN
      UPDATE public.reservation_discount
         SET value = GREATEST(pg_catalog.round(v_dsc_old::numeric * r.total / v_old_total)::bigint, 1)
       WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
      RETURNING value INTO v_dsc_new;
      SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, GREATEST(r.paid - r.final_total, 0), p_refund_way, p_note);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'return_items', p_items, 'back_to_stock', p_back_to_stock, 'money_back', v_back, 'note', p_note)
    || CASE WHEN v_dsc_new IS NOT NULL THEN pg_catalog.jsonb_build_object('discount',
         pg_catalog.jsonb_build_object('old_value', v_dsc_old, 'new_value', v_dsc_new)) ELSE '{}'::jsonb END, l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) TO authenticated;

-- sql/rpc/fn_reconcile_fix.sql
CREATE OR REPLACE FUNCTION public.fn_reconcile_fix(p_id_business bigint, p_kind text, p_id bigint)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_old jsonb; v_true jsonb; v_table text;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  PERFORM pg_catalog.set_config('app.reconcile', 'on', true);
  IF p_kind = 'batch' THEN
    PERFORM 1 FROM public.product WHERE id_business = p_id_business
      AND id = (SELECT id_product FROM public.product_finish WHERE id_business = p_id_business AND id = p_id) FOR UPDATE;
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product_finish x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'product_finish', p_id);
      RETURN false;
    END IF;
    UPDATE public.product_finish SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'product_finish';
  ELSIF p_kind = 'product' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'product', p_id);
      RETURN false;
    END IF;
    UPDATE public.product SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'product';
  ELSIF p_kind = 'bill' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'profit', x.profit, 'final_total', x.final_total, 'final_profit', x.final_profit, 'paid', x.paid) INTO v_old FROM public.reservation x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF (SELECT is_discharged FROM public.reservation WHERE id_business = p_id_business AND id = p_id) AND (v_true ->> 'final_total') <> (v_true ->> 'paid') THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'reservation', p_id);
      RETURN false;
    END IF;
    UPDATE public.reservation SET total = (v_true ->> 'total')::bigint, profit = (v_true ->> 'profit')::bigint, final_total = (v_true ->> 'final_total')::bigint, final_profit = (v_true ->> 'final_profit')::bigint, paid = (v_true ->> 'paid')::bigint WHERE id_business = p_id_business AND id = p_id;
    v_table := 'reservation';
  ELSIF p_kind = 'invoice' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'total_base', x.total_base, 'final_total', x.final_total, 'final_total_base', x.final_total_base, 'amount_paid', x.amount_paid, 'amount_paid_base', x.amount_paid_base) INTO v_old FROM public.invoice x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'invoice', p_id);
      RETURN false;
    END IF;
    UPDATE public.invoice SET total = (v_true ->> 'total')::bigint, total_base = (v_true ->> 'total_base')::bigint, final_total = (v_true ->> 'final_total')::bigint, final_total_base = (v_true ->> 'final_total_base')::bigint, amount_paid = (v_true ->> 'amount_paid')::bigint, amount_paid_base = (v_true ->> 'amount_paid_base')::bigint WHERE id_business = p_id_business AND id = p_id;
    v_table := 'invoice';
  ELSIF p_kind = 'supplier_summary' THEN
    SELECT pg_catalog.jsonb_build_object('total_due', x.total_due, 'total_due_base', x.total_due_base) INTO v_old FROM public.business_supplier_summary x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_supplier_summary', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_supplier_summary SET total_due = (v_true ->> 'total_due')::bigint, total_due_base = (v_true ->> 'total_due_base')::bigint WHERE id_business = p_id_business AND id = p_id;
    v_table := 'business_supplier_summary';
  ELSIF p_kind = 'summary' THEN
    SELECT pg_catalog.jsonb_build_object('balance', x.balance, 'tips', x.tips, 'debt', x.debt, 'customer_debt', x.customer_debt) INTO v_old FROM public.business_summary x WHERE x.id_business = p_id_business AND x.id_currency = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_summary', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_summary SET balance = (v_true ->> 'balance')::bigint, tips = (v_true ->> 'tips')::bigint, debt = (v_true ->> 'debt')::bigint, customer_debt = (v_true ->> 'customer_debt')::bigint WHERE id_business = p_id_business AND id_currency = p_id;
    v_table := 'business_summary';
  ELSIF p_kind = 'customer' THEN
    SELECT pg_catalog.jsonb_build_object('debt', x.debt) INTO v_old FROM public.business_customer x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_customer', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_customer SET debt = (v_true ->> 'debt')::bigint WHERE id_business = p_id_business AND id = p_id;
    v_table := 'business_customer';
  ELSE
    RETURN false;
  END IF;
  PERFORM public.fn_log(p_id_business, v_table, p_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'new_value', v_true), NULL, NULL);
  PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CACHE_CORRECTED', pg_catalog.format('%s %s corrected by the nightly recount', v_table, p_id),
    pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'warning', v_table, p_id);
  RETURN true;
END
$$;
ALTER FUNCTION public.fn_reconcile_fix(bigint, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reconcile_fix(bigint, text, bigint) FROM PUBLIC;

