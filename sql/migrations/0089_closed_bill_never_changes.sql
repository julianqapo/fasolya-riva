-- 0089_closed_bill_never_changes
--
-- RUNS ON: both
-- WHAT:    CLOSED BILL RULE. A closed bill's lines are cancelled, and its discount added, changed or removed, only by the
--          two corrections that may change it, refund_bill and return_items (they turn on app.bill_correction for that
--          step). cancel_order_line and set_discount now refuse a closed bill themselves (BILL_CLOSED), like
--          remove_discount already did, and the tables refuse it too: fn_reservation_order_soft_delete checks the bill,
--          and the new trigger trg_reservation_discount_guard guards the discount.
-- WHY:     they relied on the closed bill's balance check, which only catches a change that moves the total. A free
--          line, a 100%-off bill or a bill refunded to 0 keeps its total, so the change went through. Example: Riva comps
--          a table's 3 beers (100% off) and closes the bill at 0; the next day a waiter cancels the beers with "put back":
--          stock goes up by 3 beers that were drunk, they vanish from that day's sales, and the nightly check sees
--          nothing wrong because the rows still add up.
-- MATCHES: sql/rpc/cancel_order_line.sql, set_discount.sql, refund_bill.sql, return_items.sql;
--          sql/triggers/fn_reservation_order_soft_delete.sql, fn_reservation_discount_guard.sql;
--          sql/tables/reservation_order.sql, reservation_discount.sql; sql/RULES.md CLOSED BILL RULE

-- rpc/cancel_order_line.sql
CREATE OR REPLACE FUNCTION public.cancel_order_line(p_id_reservation_order bigint, p_is_wasted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_bill bigint; v_closed boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_order_line');
  SELECT id_reservation INTO v_bill FROM public.reservation_order WHERE id_business = l.o_id_business AND id = p_id_reservation_order;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('order line %s not found', p_id_reservation_order), 'reservation_order', p_id_reservation_order);
  END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  -- CLOSED BILL RULE (0089): a closed bill never changes; an item comes back only through return_items. Checked here
  -- too, not only by the balance check: a free line, or a bill at 0, would keep the total and slip through.
  IF v_closed THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed: return the item instead', v_bill), 'reservation_order', p_id_reservation_order);
  END IF;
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
CREATE OR REPLACE FUNCTION public.set_discount(p_id_reservation bigint, p_id_invoice bigint, p_type public.discount_type, p_value bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_paid bigint; v_final bigint; v_closed boolean;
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
    SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    IF v_closed THEN   -- CLOSED BILL RULE (0089): a bill at 0 would keep its total and slip past the balance check
      PERFORM public.fn_raise('BILL_CLOSED', 'a closed bill''s discount changes only through refund_bill', 'reservation', p_id_reservation);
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

-- rpc/refund_bill.sql
CREATE OR REPLACE FUNCTION public.refund_bill(p_request_key uuid, p_id_reservation bigint, p_amount bigint, p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; r public.reservation%ROWTYPE; v_back jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'refund_bill',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'a', p_amount, 'w', p_refund_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF NOT r.is_discharged OR p_amount IS NULL OR p_amount <= 0 OR p_amount > r.final_total THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'refund_bill is for a closed bill, at most its total; an open bill gets a discount', 'reservation', p_id_reservation);
  END IF;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (trg_reservation_discount_guard)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
  VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, 'amount', (r.total - r.final_total) + p_amount)
  ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = 'amount', value = EXCLUDED.value, id_staff = EXCLUDED.id_staff;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_refund_way, p_note);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'refund_bill', p_amount, 'money_back', v_back, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.refund_bill(uuid, bigint, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.refund_bill(uuid, bigint, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.refund_bill(uuid, bigint, bigint, public.payment_method, text) TO authenticated;

-- rpc/return_items.sql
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

-- triggers/fn_reservation_order_soft_delete.sql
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

-- triggers/fn_reservation_discount_guard.sql
CREATE FUNCTION public.fn_reservation_discount_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := COALESCE(NEW.id_business, OLD.id_business); v_res bigint := COALESCE(NEW.id_reservation, OLD.id_reservation);
BEGIN
  IF (SELECT is_discharged FROM public.reservation WHERE id_business = v_biz AND id = v_res)
     AND COALESCE(pg_catalog.current_setting('app.bill_correction', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s.%s is closed: its discount changes only through refund_bill or return_items',
      v_biz, v_res), 'reservation_discount', v_res);
  END IF;
  RETURN COALESCE(NEW, OLD);
END
$$;
ALTER FUNCTION public.fn_reservation_discount_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_discount_guard() FROM PUBLIC;

CREATE TRIGGER trg_reservation_discount_guard BEFORE INSERT OR UPDATE OR DELETE ON public.reservation_discount
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_discount_guard();
