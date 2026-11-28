-- 0145_checkout_quantity_errors
--
-- RUNS ON: cloud
-- WHAT:    checkout_order checks each line's quantity with fn_check_quantity (0144): at most 3 decimals and below
--          100,000,000,000 (QUANTITY_DECIMALS, NUMBER_TOO_BIG, NUMBER LIMIT RULE).
-- WHY:     The same finding as 0144, for the customer's checkout: a quantity of 0.0004 became 0.000 in
--          reservation_order_pending and failed its CHECK with no code, so the customer saw "Something went wrong". It is
--          its own migration because checkout_order exists on the cloud only (one migration never mixes groups).
-- SAFE:    Replaces one function with the same inputs; no table changes.
-- MATCHES: sql/rpc/checkout_order.sql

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
  IF p_order_type IS NULL OR p_lines IS NULL OR pg_catalog.jsonb_typeof(p_lines) <> 'array' OR pg_catalog.jsonb_array_length(p_lines) = 0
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
