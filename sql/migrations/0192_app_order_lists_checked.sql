-- 0192_app_order_lists_checked
--
-- RUNS ON: cloud
-- WHAT:    approve_online_order_cloud refuses an unticked line that is not a line of the order being approved, and a list
--          that is not {id, reason} objects (INVALID_VALUE, saving nothing). checkout_order refuses an item that is not an
--          object with a whole-number product, a number quantity and a text note or none (INVALID_VALUE), as send_order does.
-- WHY:     REQUEST VALIDATION RULE: no request is trusted. The shop PC already refused an unticked line from another order
--          (shop-pc/server/src/orders.ts), the cloud ignored it and approved the whole order. Example: Sara orders a fish and
--          a drink at Adam's (no shop PC); the waiter refuses the drink, but a faulty request names a line of another order;
--          the cloud approves both, and the refused drink is billed and sent to the bar. In checkout_order a product id
--          written as text failed with a raw error, which the app shows as "Something went wrong", and a note sent as an
--          object was saved as its JSON text.
-- SAFE:    Only refuses requests the apps never send (they send the lines of the order shown, and numbers); nothing saved
--          changes.
-- MATCHES: sql/rpc/approve_online_order_cloud.sql, sql/rpc/checkout_order.sql

-- sql/rpc/approve_online_order_cloud.sql
CREATE OR REPLACE FUNCTION public.approve_online_order_cloud(p_order_group uuid, p_rejected jsonb DEFAULT '[]')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; f public.reservation_order_pending%ROWTYPE; v_lines jsonb; v_res jsonb := '{}'::jsonb; v_rej bigint[]; v_n integer;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  PERFORM public.fn_require_subscription(l.o_id_business);   -- SUBSCRIPTION RULE: no online orders without paid time (0114)
  PERFORM 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id FOR UPDATE;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 OR EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group
       AND (status <> 'pending' OR (is_gift_wish AND id_customer_gifter IS NULL))) THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'this order was cancelled or handled already', 'reservation_order_pending', NULL);
  END IF;
  -- REQUEST VALIDATION RULE (0192): the unticked lines are a list of {id, reason}, each a line of THIS order. Before 0192 an
  -- id from another order was ignored, so the line the waiter meant to refuse was approved and billed. Two checks: the
  -- second needs a list.
  IF p_rejected IS NOT NULL AND pg_catalog.jsonb_typeof(p_rejected) <> 'array' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the unticked items are a list', 'reservation_order_pending', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x
              WHERE pg_catalog.jsonb_typeof(x) <> 'object' OR COALESCE(x ->> 'id', '') !~ '^[0-9]{1,18}$'
                 OR COALESCE(pg_catalog.jsonb_typeof(x -> 'reason'), 'null') NOT IN ('string', 'null')
                 OR NOT EXISTS (SELECT 1 FROM public.reservation_order_pending p WHERE p.id_business = l.o_id_business
                                   AND p.order_group = p_order_group AND p.id = (x ->> 'id')::bigint)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an unticked item is not in this order', 'reservation_order_pending', NULL);
  END IF;
  SELECT pg_catalog.array_agg((x ->> 'id')::bigint) INTO v_rej FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x WHERE pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '') THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'give a reason for each unticked item', 'reservation_order_pending', NULL);
  END IF;
  SELECT * INTO f FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id LIMIT 1;
  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity, 'note', note,
           'price_shown', price_shown) ORDER BY id)
    INTO v_lines FROM public.reservation_order_pending
   WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  IF v_lines IS NOT NULL THEN
    IF f.is_gift_wish THEN
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, 'on_site', f.id_customer_gifter, f.id_reservation_gifter,
        NULL, NULL, f.id_reservation);
    ELSE
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, f.order_type, f.id_customer, f.id_reservation,
        f.delivery_phone, f.delivery_address, NULL);
    END IF;
    UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(), updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  END IF;
  UPDATE public.reservation_order_pending p SET status = 'rejected', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(),
         rejected_reason = x ->> 'reason', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
    FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x
   WHERE p.id_business = l.o_id_business AND p.order_group = p_order_group AND p.id = (x ->> 'id')::bigint;
  RETURN v_res || pg_catalog.jsonb_build_object('rejected', pg_catalog.to_jsonb(COALESCE(v_rej, '{}')));
END
$$;
ALTER FUNCTION public.approve_online_order_cloud(uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_online_order_cloud(uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_online_order_cloud(uuid, jsonb) TO authenticated;

-- sql/rpc/checkout_order.sql
CREATE OR REPLACE FUNCTION public.checkout_order(p_request_key uuid, p_id_business bigint, p_lines jsonb, p_order_type public.order_type,
  p_id_contact bigint DEFAULT NULL, p_id_customer_location bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint; v_phone text; v_addr text; v_group uuid := gen_random_uuid();
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  -- INPUT SIZE RULE (0143): the same limit as a staff "Send" (0112), checked before the business lock below is taken. Why:
  -- saving an order holds that lock, so one checkout of 20,000 items froze every tablet of the restaurant for seconds, and
  -- approving it would hold the lock for minutes. A quantity is never limited: 60 colas are one item.
  IF pg_catalog.jsonb_typeof(p_lines) = 'array' AND pg_catalog.jsonb_array_length(p_lines) > 1000 THEN
    PERFORM public.fn_raise('TOO_MANY_ITEMS', 'One order can have at most 1,000 different items. Send the rest as a second order.',
      'reservation_order_pending', NULL);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  v_prev := public.fn_request_key_begin(p_id_business, p_request_key, 'checkout_order', pg_catalog.jsonb_build_object(
    'u', v_me, 'l', p_lines, 't', p_order_type, 'c', p_id_contact, 'a', p_id_customer_location));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- REQUEST VALIDATION RULE (0192): each item an object with a whole-number product, a number quantity and a text note or
  -- none, as send_order checks them; before 0192 a product id written as text failed with a raw error ("Something went
  -- wrong") and a note sent as an object was saved as its JSON text. Alone first: the checks below need a list.
  IF p_lines IS NULL OR pg_catalog.jsonb_typeof(p_lines) <> 'array' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose at least one item, each more than 0', NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x
              WHERE pg_catalog.jsonb_typeof(x) <> 'object' OR COALESCE(x ->> 'id_product', '') !~ '^[0-9]{1,18}$'
                 OR pg_catalog.jsonb_typeof(x -> 'quantity') IS DISTINCT FROM 'number'
                 OR COALESCE(pg_catalog.jsonb_typeof(x -> 'note'), 'null') NOT IN ('string', 'null')) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose at least one item, each more than 0', NULL, NULL);
  END IF;
  IF p_order_type IS NULL OR pg_catalog.jsonb_array_length(p_lines) = 0
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x WHERE NOT COALESCE((x ->> 'quantity')::numeric > 0 AND (x ->> 'quantity')::numeric < 'Infinity', false)) THEN   -- NaN passes "<= 0"
    PERFORM public.fn_raise('INVALID_VALUE', 'choose at least one item, each more than 0', NULL, NULL);
  END IF;
  -- INPUT SIZE RULE (0083): the table refuses it too; this gives the clear message first
  -- NUMBER LIMIT RULE (0145): each quantity has at most 3 decimals and is below 100,000,000,000
  PERFORM public.fn_check_quantity((x ->> 'quantity')::numeric, 'reservation_order_pending', NULL)
     FROM pg_catalog.jsonb_array_elements(p_lines) x;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x WHERE pg_catalog.char_length(x ->> 'note') > 500) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a note has at most 500 characters', NULL, NULL);
  END IF;
  IF p_order_type = 'on_site' THEN
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  ELSIF p_order_type = 'delivery' THEN
    SELECT phone_number INTO v_phone FROM public.customer_contact WHERE id = p_id_contact AND id_customer = v_me;
    -- CITY LIST RULE (0118): country, province, city (English, with the Arabic name when there is one), street, unit; an
    -- address saved before 0118 is copied as it was typed
    SELECT pg_catalog.concat_ws(', ', k.name_en, COALESCE(c.province_en, NULLIF(l.province, '')),
             COALESCE(c.name_en || COALESCE(' (' || c.name_ar || ')', ''), l.city), l.street, NULLIF(l.unit_number, '')) INTO v_addr
      FROM public.customer_location l
      LEFT JOIN public.city c ON c.id = l.id_city
      LEFT JOIN public.country k ON k.id = c.id_country
     WHERE l.id = p_id_customer_location AND l.id_customer = v_me;
    IF v_phone IS NULL OR v_addr IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'choose your phone and address', NULL, NULL); END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x
              WHERE NOT EXISTS (SELECT 1 FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu
                                 WHERE p.id_business = p_id_business AND p.id = (x ->> 'id_product')::bigint
                                   AND p.is_active AND NOT p.is_deleted AND NOT m.is_deleted)) THEN   -- what get_menu shows (0085)
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', 'an item is not sold now', 'product', NULL);
  END IF;
  INSERT INTO public.reservation_order_pending (id_business, id_reservation, order_group, order_type, id_product, quantity, note, id_customer,
    id_contact, id_customer_location, delivery_phone, delivery_address)
  SELECT p_id_business, v_bill, v_group, p_order_type, (x ->> 'id_product')::bigint, (x ->> 'quantity')::numeric, x ->> 'note', v_me,
         CASE WHEN p_order_type = 'delivery' THEN p_id_contact END, CASE WHEN p_order_type = 'delivery' THEN p_id_customer_location END,
         v_phone, v_addr
    FROM pg_catalog.jsonb_array_elements(p_lines) x;
  RETURN public.fn_request_key_finish(p_id_business, p_request_key, pg_catalog.jsonb_build_object('order_group', v_group));
END
$$;
ALTER FUNCTION public.checkout_order(uuid, bigint, jsonb, public.order_type, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.checkout_order(uuid, bigint, jsonb, public.order_type, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.checkout_order(uuid, bigint, jsonb, public.order_type, bigint, bigint) TO authenticated;
