-- 0085_order_only_what_the_menu_shows
--
-- RUNS ON: cloud
-- WHAT:    A new app order or gift wish is saved only for a business that is not closed and a product that the menu shows:
--          active, not removed, in a menu section that is not removed. Held by the table (new BEFORE INSERT trigger
--          trg_reservation_order_pending_available: BUSINESS_CLOSED, PRODUCT_UNAVAILABLE) and checked first by checkout_order
--          and create_gift_wish. get_menu refuses a closed business (BUSINESS_CLOSED) and an unknown one (NOT_FOUND).
-- WHY:     checkout_order accepted a product of a removed menu section, which get_menu hides, and get_menu still showed a
--          closed business's menu. Example: Riva removes the "Breakfast" section at 12:00; a phone that still had the old
--          menu open orders a breakfast plate at 12:05, and the kitchen gets an order for a dish Riva no longer serves.
--          Example: Riva closes her café; its link still showed the full menu instead of "This business is closed".
-- MATCHES: sql/triggers/fn_reservation_order_pending_available.sql; sql/rpc/checkout_order.sql, create_gift_wish.sql,
--          get_menu.sql; sql/tables/reservation_order_pending.sql; sql/RULES.md CLOSED BUSINESS RULE, CHECKOUT RULE

-- triggers/fn_reservation_order_pending_available.sql
CREATE FUNCTION public.fn_reservation_order_pending_available()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = NEW.id_business AND closed_at IS NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', NEW.id_business), 'business', NEW.id_business);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu
                  WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_active AND NOT p.is_deleted AND NOT m.is_deleted) THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold now', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_available() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_available() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_available BEFORE INSERT ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_pending_available();

-- rpc/checkout_order.sql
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
  PERFORM public.fn_block_on_lockdown(p_id_business);
  v_prev := public.fn_request_key_begin(p_id_business, p_request_key, 'checkout_order', pg_catalog.jsonb_build_object(
    'u', v_me, 'l', p_lines, 't', p_order_type, 'c', p_id_contact, 'a', p_id_customer_location));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF p_order_type IS NULL OR p_lines IS NULL OR pg_catalog.jsonb_typeof(p_lines) <> 'array' OR pg_catalog.jsonb_array_length(p_lines) = 0
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x WHERE NOT COALESCE((x ->> 'quantity')::numeric > 0 AND (x ->> 'quantity')::numeric < 'Infinity', false)) THEN   -- NaN passes "<= 0"
    PERFORM public.fn_raise('INVALID_VALUE', 'choose at least one item, each more than 0', NULL, NULL);
  END IF;
  -- INPUT SIZE RULE (0083): the table refuses it too; this gives the clear message first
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
    SELECT pg_catalog.concat_ws(', ', NULLIF(province, ''), city, street, NULLIF(unit_number, '')) INTO v_addr
      FROM public.customer_location WHERE id = p_id_customer_location AND id_customer = v_me;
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

-- rpc/create_gift_wish.sql
CREATE OR REPLACE FUNCTION public.create_gift_wish(p_id_business bigint, p_id_product bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM public.fn_block_on_lockdown(p_id_business);
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'gift wishes are for restaurants', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted AND nickname IS NOT NULL;
  IF NOT FOUND THEN PERFORM public.fn_raise('NICKNAME_REQUIRED', 'choose a nickname first', 'customer', NULL); END IF;
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  PERFORM 1 FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu   -- what get_menu shows (0085)
   WHERE p.id_business = p_id_business AND p.id = p_id_product AND p.is_active AND NOT p.is_deleted AND NOT m.is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', 'this item is not sold now', 'product', p_id_product); END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = p_id_business AND id_customer = v_me AND is_gift_wish AND status = 'pending') THEN
    PERFORM public.fn_raise('WISH_EXISTS', 'you already have an open wish here', 'reservation_order_pending', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order_pending p JOIN public.business b ON b.id = p.id_business
              WHERE p.id_business = p_id_business AND p.id_customer = v_me AND p.is_gift_wish AND p.status = 'approved'
                AND pg_catalog.date_trunc('month', p.approved_at AT TIME ZONE b.timezone) = pg_catalog.date_trunc('month', pg_catalog.now() AT TIME ZONE b.timezone)) THEN
    PERFORM public.fn_raise('WISH_MONTH_USED', 'you already received a gift here this month', 'reservation_order_pending', NULL);
  END IF;
  INSERT INTO public.reservation_order_pending (id_business, id_reservation, order_group, order_type, id_product, quantity, id_customer, is_gift_wish)
  VALUES (p_id_business, v_bill, gen_random_uuid(), 'on_site', p_id_product, 1, v_me, true) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;

-- rpc/get_menu.sql
CREATE OR REPLACE FUNCTION public.get_menu(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();
  -- CLOSED BUSINESS RULE (0085): the link of a closed business shows "This business is closed", never its menu
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business AND closed_at IS NOT NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;

  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'id_menu', p.id_menu, 'section', m.name, 'name', p.name,
           'unit', p.unit, 'price', pp.price, 'available', p.is_prepared OR p.item_left > 0,
           'photos', (SELECT COALESCE(pg_catalog.jsonb_agg(i.cloud_path ORDER BY i.is_main DESC, i.id), '[]'::jsonb) FROM public.product_img i
                       WHERE i.id_business = p.id_business AND i.id_product = p.id AND i.is_uploaded)) ORDER BY m.id, p.id)
    FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu AND NOT m.is_deleted
    JOIN public.product_price pp ON pp.id_business = p.id_business AND pp.id_product = p.id
   WHERE p.id_business = p_id_business AND p.is_active AND NOT p.is_deleted), '[]'::jsonb);
END
$$;
