-- checkout_order(p_request_key uuid, p_id_business bigint, p_lines jsonb, p_order_type public.order_type,
--   p_id_contact bigint DEFAULT NULL, p_id_customer_location bigint DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   cloud only
-- PURPOSE:   A customer places an order (CHECKOUT RULE): every line of the checkout in one call, sharing one order_group the
--            function makes. The customer, the bill (on-site: the caller's own open join here) and the delivery phone
--            and address (copied from the caller's own saved rows, the address with its city and country names, CITY LIST
--            RULE) are found by the function, never sent.
-- INPUTS:    p_request_key; the business; [{id_product, quantity, note}], 1 to 1,000 items (INPUT SIZE RULE, 0143); on_site,
--            takeaway or delivery; for delivery the saved phone and address chosen
-- OUTPUT:    {"order_group": uuid}
-- TABLES:    customer_contact, customer_location, city, country, join_table, reservation, product, menu (read), reservation_order_pending (insert; its
--            trigger saves each line's current price as price_shown, SHOWN PRICE RULE; a product with no price: PRICE_MISSING)
-- LOCKS:     the business lock, request_key
-- CHECKS:    a customer with an account (NOT_FOUND); at most 1,000 items, checked before the business lock is taken
--            (TOO_MANY_ITEMS, INPUT SIZE RULE, 0143); an open business (BUSINESS_CLOSED); lines given
--            with quantity > 0 (INVALID_VALUE), at most 3 decimals and below 100,000,000,000 (QUANTITY_DECIMALS, NUMBER_TOO_BIG,
--            NUMBER LIMIT RULE, 0145); each note of at most 500 characters (INVALID_VALUE, 0083); on-site: seated here
--            (NOT_SEATED); delivery: the caller's own phone and address (NOT_FOUND); active products of this business, in a menu
--            section that is not removed, as get_menu shows them (PRODUCT_UNAVAILABLE, 0085; the table's trigger holds it too);
--            a takeaway or delivery only while the customer has fewer than 3 waiting here and sent fewer than 10 in 30 minutes
--            (TOO_MANY_ORDERS, ORDER FLOOD RULE, 0395: the table's trigger, so sending a cancelled one again counts too)
-- CALLED BY: the customer app's checkout, through the cloud API
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, TOO_MANY_ITEMS, BUSINESS_CLOSED, INVALID_VALUE, QUANTITY_DECIMALS, NUMBER_TOO_BIG (NUMBER
--            LIMIT RULE, 0145), NOT_SEATED, PRODUCT_UNAVAILABLE, PRICE_MISSING, TOO_MANY_ORDERS, REQUEST_KEY_*

CREATE FUNCTION public.checkout_order(p_request_key uuid, p_id_business bigint, p_lines jsonb, p_order_type public.order_type,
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
