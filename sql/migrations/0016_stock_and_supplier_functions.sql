-- 0016_stock_and_supplier_functions
--
-- RUNS ON: both
-- WHAT:    Supplier invoices (create, pay / refund / write off, cancel a payment), stock batches
--          (receive, correct, delete a batch typed by mistake), and stock that leaves a batch for a
--          reason other than a sale (damage, write-off, consumption, return to supplier, and undoing one).
-- WHY:     Every stock and supplier action is one function with its permission and its Log row
--          (WRITE-FLOW RULE, MISSING FUNCTION RULE).
-- MATCHES: sql/rpc/<name>.sql for each function below.

-- rpc/create_invoice.sql
CREATE FUNCTION public.create_invoice(p_request_key uuid, p_id_supplier bigint, p_id_currency bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_num bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_invoice',
    pg_catalog.jsonb_build_object('s', p_id_supplier, 'c', p_id_currency));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  PERFORM 1 FROM public.supplier WHERE id_business = l.o_id_business AND id = p_id_supplier AND is_active AND NOT is_deleted;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.invoice (id_business, id_supplier, id_currency, exchange_rate, inv_num)
  VALUES (l.o_id_business, p_id_supplier, p_id_currency, public.fn_current_rate(l.o_id_business, p_id_currency), 0)
  RETURNING id, inv_num INTO v_id, v_num;
  PERFORM public.fn_log(l.o_id_business, 'invoice', v_id, 'insert',
    pg_catalog.jsonb_build_object('id_supplier', p_id_supplier, 'id_currency', p_id_currency, 'inv_num', v_num), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_invoice', v_id, 'inv_num', v_num));
END
$$;
ALTER FUNCTION public.create_invoice(uuid, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_invoice(uuid, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_invoice(uuid, bigint, bigint) TO authenticated;

-- rpc/receive_stock.sql
CREATE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_cost bigint, p_source public.batch_source,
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
  IF p_quantity IS NULL OR p_quantity <= 0 OR p_cost IS NULL OR p_cost < 0 THEN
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
ALTER FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) TO authenticated;

-- rpc/correct_batch.sql
CREATE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_cost bigint, p_note text DEFAULT NULL)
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
  IF p_quantity IS NULL OR p_quantity <= 0 OR p_cost IS NULL OR p_cost < 0 THEN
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
ALTER FUNCTION public.correct_batch(bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) TO authenticated;

-- rpc/delete_unused_batch.sql
CREATE FUNCTION public.delete_unused_batch(p_id_product_finish bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  DELETE FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'delete', pg_catalog.jsonb_build_object(
    'id_product', b.id_product, 'quantity', b.quantity, 'cost', b.cost, 'id_invoice', b.id_invoice), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('deleted', true);
END
$$;
ALTER FUNCTION public.delete_unused_batch(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_unused_batch(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_unused_batch(bigint) TO authenticated;

-- rpc/record_invoice_payment.sql
CREATE FUNCTION public.record_invoice_payment(p_request_key uuid, p_id_invoice bigint, p_type public.invoice_transaction_type, p_amount bigint,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_supplier bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('pay_suppliers');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_invoice_payment', pg_catalog.jsonb_build_object(
    'i', p_id_invoice, 't', p_type, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT id_supplier INTO v_supplier FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'invoice', p_id_invoice);
  END IF;
  IF p_type IS NULL OR (p_type = 'write_off') <> (p_payment_method IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a payment or refund needs a method; a write-off has none', 'invoice', p_id_invoice);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.invoice_transaction (id_business, id_supplier, id_invoice, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, amount_in_invoice_currency, id_staff, note)
  VALUES (l.o_id_business, v_supplier, p_id_invoice, p_id_currency, 1, p_type, p_payment_method,
    CASE WHEN p_type = 'refund' THEN -p_amount ELSE p_amount END, 0, 0, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'invoice_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_invoice', p_id_invoice, 'type', p_type, 'amount', p_amount, 'id_currency', p_id_currency), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, bigint, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, bigint, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, bigint, bigint, public.payment_method, text) TO authenticated;

-- rpc/cancel_invoice_transaction.sql
CREATE FUNCTION public.cancel_invoice_transaction(p_id_invoice_transaction bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.invoice_transaction%ROWTYPE; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_supplier_payment');
  SELECT * INTO o FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id = p_id_invoice_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('row %s not found', p_id_invoice_transaction), 'invoice_transaction', p_id_invoice_transaction);
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = o.id_invoice FOR UPDATE;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'invoice_transaction', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'invoice_transaction', o.id);
  END IF;
  INSERT INTO public.invoice_transaction (id_business, id_supplier, id_invoice, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, amount_in_invoice_currency, id_staff, id_reversed_transaction, note)
  VALUES (l.o_id_business, o.id_supplier, o.id_invoice, o.id_currency, 1, o.type, o.payment_method, -o.amount, 0, 0, o.id_staff, o.id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'invoice_transaction', o.id, 'insert',
    pg_catalog.jsonb_build_object('cancelled_by', v_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_invoice_transaction(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_invoice_transaction(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_invoice_transaction(bigint, text) TO authenticated;

-- rpc/fn_record_movement.sql
CREATE FUNCTION public.fn_record_movement(p_function text, p_type public.movement_type, p_request_key uuid, p_id_product_finish bigint,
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
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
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

-- rpc/record_damage.sql
CREATE FUNCTION public.record_damage(p_request_key uuid, p_id_product_finish bigint, p_quantity numeric, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.fn_record_movement('record_damage', 'damaged', p_request_key, p_id_product_finish, p_quantity, p_note)
$$;
ALTER FUNCTION public.record_damage(uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_damage(uuid, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_damage(uuid, bigint, numeric, text) TO authenticated;

-- rpc/record_write_off.sql
CREATE FUNCTION public.record_write_off(p_request_key uuid, p_id_product_finish bigint, p_quantity numeric, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.fn_record_movement('record_write_off', 'write_off', p_request_key, p_id_product_finish, p_quantity, p_note)
$$;
ALTER FUNCTION public.record_write_off(uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_write_off(uuid, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_write_off(uuid, bigint, numeric, text) TO authenticated;

-- rpc/record_consumption.sql
CREATE FUNCTION public.record_consumption(p_request_key uuid, p_id_product_finish bigint, p_quantity numeric, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.fn_record_movement('record_consumption', 'consumed', p_request_key, p_id_product_finish, p_quantity, p_note)
$$;
ALTER FUNCTION public.record_consumption(uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_consumption(uuid, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_consumption(uuid, bigint, numeric, text) TO authenticated;

-- rpc/record_return_to_supplier.sql
CREATE FUNCTION public.record_return_to_supplier(p_request_key uuid, p_id_product_finish bigint, p_quantity numeric, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.fn_record_movement('record_return_to_supplier', 'returned_to_supplier', p_request_key, p_id_product_finish, p_quantity, p_note)
$$;
ALTER FUNCTION public.record_return_to_supplier(uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_return_to_supplier(uuid, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_return_to_supplier(uuid, bigint, numeric, text) TO authenticated;

-- rpc/cancel_movement.sql
CREATE FUNCTION public.cancel_movement(p_id_product_finish_movement bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.product_finish_movement%ROWTYPE; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  SELECT * INTO o FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id = p_id_product_finish_movement;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('movement %s not found', p_id_product_finish_movement),
      'product_finish_movement', p_id_product_finish_movement);
  END IF;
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
