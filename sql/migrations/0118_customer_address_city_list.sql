-- 0118_customer_address_city_list
--
-- RUNS ON: cloud
-- WHAT:    CITY LIST RULE for customers: a delivery address picks its city from the city list.
--          - customer_location gets id_city (the city gives the province and country); the typed columns city and
--            province stay only for addresses saved before (city may now be empty);
--          - every new address must have a listed city (CHECK and FOREIGN KEY, NOT VALID: SAFE CONSTRAINT RULE; an older
--            address keeps its typed city, since typed text cannot be matched to a list row safely);
--          - add_location takes the city from the list (p_id_city) instead of typed city and province;
--          - checkout_order copies the address onto the order with the country, province and city names.
-- WHY:     Owner's decision, 2026-11-25: customers and businesses use the same city list. Example: a customer saves
--          "Erbil" from the list; the restaurant's delivery screen shows "Iraq, Erbil Governorate, Erbil (أربيل),
--          100 Street, Building 4", the same city name whoever typed it.
-- MATCHES: sql/tables/customer_location.sql, sql/rpc/add_location.sql, sql/rpc/checkout_order.sql; sql/RULES.md
--          CITY LIST RULE, CHECKOUT RULE

ALTER TABLE public.customer_location ADD COLUMN id_city bigint NULL;
ALTER TABLE public.customer_location ALTER COLUMN city DROP NOT NULL;
ALTER TABLE public.customer_location ADD CONSTRAINT customer_location_city_fkey
  FOREIGN KEY (id_city) REFERENCES public.city (id) ON DELETE RESTRICT NOT VALID;
ALTER TABLE public.customer_location ADD CONSTRAINT customer_location_city_check CHECK (id_city IS NOT NULL) NOT VALID;

DROP FUNCTION public.add_location(text, text, text, text);
CREATE FUNCTION public.add_location(p_id_city bigint, p_street text, p_unit_number text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.btrim(COALESCE(p_street, '')) = '' OR pg_catalog.char_length(p_street) > 200
     OR pg_catalog.char_length(COALESCE(p_unit_number, '')) > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a street is required; street and unit have at most 200 characters', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  PERFORM 1 FROM public.city WHERE id = p_id_city;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('city %s is not on the list', p_id_city), 'city', p_id_city); END IF;
  INSERT INTO public.customer_location (id_customer, id_city, street, unit_number)
  VALUES (v_me, p_id_city, pg_catalog.btrim(p_street), NULLIF(pg_catalog.btrim(p_unit_number), '')) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_location(bigint, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_location(bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_location(bigint, text, text) TO authenticated;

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
