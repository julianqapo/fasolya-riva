-- 0251_three_cancels_request_keys
--
-- RUNS ON: both
-- WHAT:    cancel_order_line, cancel_online_order and remove_discount take a request key (p_request_key, last, DEFAULT NULL;
--          REQUEST KEY RULE), as the other cancels do since 0231 and 0248: "Try again" after a lost reply returns the first
--          result. The same key with the other wasted choice (a dish or an app order) is REQUEST_KEY_REUSED. cancel_online_order
--          also answers an order that is already cancelled with ALREADY_CANCELLED, no longer STATUS_ALREADY_CHANGED ("on its
--          way or handed over"). Without a key each works as before.
-- WHY:     On slow Wi-Fi the cancel was saved but its reply was lost, and Try again said someone else did it. Nothing was
--          saved twice, but staff could not tell whether their own tap worked. Example: a waiter cancels table 4's burger and
--          Try again says "This item was already cancelled on another device"; an app order's Try again said "Someone else
--          moved this order", which read like it had gone out for delivery.
-- SAFE:    The old inputs keep their names and places and the new one has a default, so an app on the version before still
--          cancels (Going back). No table changes; no row is touched.
-- MATCHES: sql/rpc/cancel_order_line.sql, sql/rpc/cancel_online_order.sql, sql/rpc/remove_discount.sql; sql/RULES.md REQUEST
--          KEY RULE
DROP FUNCTION public.cancel_order_line(bigint, boolean);
DROP FUNCTION public.cancel_online_order(bigint, text, boolean);
DROP FUNCTION public.remove_discount(bigint, bigint);

-- rpc/cancel_order_line.sql
CREATE FUNCTION public.cancel_order_line(p_id_reservation_order bigint, p_is_wasted boolean, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_bill bigint; v_closed boolean; v_prev jsonb; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_order_line');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0251)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_order_line',
      pg_catalog.jsonb_build_object('t', p_id_reservation_order, 'w', COALESCE(p_is_wasted, false)));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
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
  v_out := pg_catalog.jsonb_build_object('id_reservation_order', p_id_reservation_order);
  IF p_request_key IS NOT NULL THEN RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_out); END IF;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.cancel_order_line(bigint, boolean, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_order_line(bigint, boolean, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_order_line(bigint, boolean, uuid) TO authenticated;

-- rpc/cancel_online_order.sql
CREATE FUNCTION public.cancel_online_order(p_id_customer_order_tracking bigint, p_reason text, p_is_wasted boolean, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_bill bigint; v_paid numeric; v_status public.order_step; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0251)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_online_order',
      pg_catalog.jsonb_build_object('t', p_id_customer_order_tracking, 'w', COALESCE(p_is_wasted, false)));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;

  IF pg_catalog.btrim(COALESCE(p_reason, '')) = '' THEN PERFORM public.fn_raise('NOTE_REQUIRED', 'say why, the customer sees it', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT id_reservation INTO v_bill FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order not found', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT paid INTO v_paid FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  SELECT status INTO v_status FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking FOR UPDATE;
  IF v_status = 'cancelled' THEN   -- another tablet cancelled it: said so, never "on its way" (0251)
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this order is already cancelled', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
  IF v_status NOT IN ('preparing', 'done') THEN
    PERFORM public.fn_raise('STATUS_ALREADY_CHANGED', 'the order is on its way or handed over', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
  IF v_paid > 0 THEN PERFORM public.fn_raise('REFUND_FIRST', 'refund what the customer paid first', 'reservation', v_bill); END IF;
  UPDATE public.reservation_order SET is_deleted = true, is_wasted = COALESCE(p_is_wasted, false), deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id_reservation = v_bill AND parent_order_id IS NULL AND NOT is_deleted;
  INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason)
  VALUES (l.o_id_business, p_id_customer_order_tracking, 'cancelled', p_reason) RETURNING id INTO v_id;
  PERFORM public.discharge_reservation(l.o_id_business, v_bill);
  PERFORM public.fn_log(l.o_id_business, 'customer_order_tracking', v_id, 'update', pg_catalog.jsonb_build_object('status', 'cancelled', 'reason', p_reason, 'id_reservation', v_bill), l.o_id_staff, NULL);
  v_out := pg_catalog.jsonb_build_object('id', v_id);
  IF p_request_key IS NOT NULL THEN RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_out); END IF;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.cancel_online_order(bigint, text, boolean, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_online_order(bigint, text, boolean, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_online_order(bigint, text, boolean, uuid) TO authenticated;

-- rpc/remove_discount.sql
CREATE FUNCTION public.remove_discount(p_id_reservation bigint, p_id_invoice bigint, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_closed boolean; v_id bigint; v_prev jsonb; v_out jsonb := pg_catalog.jsonb_build_object('removed', true);
BEGIN
  IF (p_id_reservation IS NULL) = (p_id_invoice IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'give exactly one bill or invoice', NULL, NULL);
  END IF;
  SELECT * INTO l FROM public.fn_staff_login(CASE WHEN p_id_reservation IS NOT NULL THEN 'give_discount' ELSE 'receive_stock' END);
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0251)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'remove_discount',
      pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_id_invoice));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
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
  IF p_request_key IS NOT NULL THEN RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_out); END IF;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.remove_discount(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_discount(bigint, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_discount(bigint, bigint, uuid) TO authenticated;
