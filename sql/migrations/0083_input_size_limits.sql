-- 0083_input_size_limits
--
-- RUNS ON: cloud
-- WHAT:    INPUT SIZE RULE: an app order's note has at most 500 characters (reservation_order_pending), and a push
--          subscription's endpoint at most 2000, its keys at most 200 (customer_push_subscription, staff_push_subscription).
--          Held by the tables (CHECK, NOT VALID: SAFE CONSTRAINT RULE) and checked first by checkout_order and
--          save_push_subscription for a clear message (INVALID_VALUE). The rows that break them are repaired first: a note is
--          cut to 500 characters, an impossible push subscription is removed (it can never deliver; the app saves it again).
-- WHY:     Anyone who signs up can send these, and nothing limited their size. Example: someone writes a note of a million
--          characters on one app order; Riva's waiting-orders screen slows down, and once approved the kitchen printer prints
--          metres of paper. These tables are cloud only and never synced, so the table rule comes in the same update.
-- MATCHES: sql/tables/reservation_order_pending.sql, customer_push_subscription.sql, staff_push_subscription.sql;
--          sql/rpc/checkout_order.sql, sql/rpc/save_push_subscription.sql; sql/RULES.md INPUT SIZE RULE

UPDATE public.reservation_order_pending SET note = pg_catalog.left(note, 500) WHERE pg_catalog.char_length(note) > 500;
DELETE FROM public.customer_push_subscription WHERE pg_catalog.char_length(endpoint) > 2000 OR pg_catalog.char_length(p256dh) > 200
   OR pg_catalog.char_length(auth_secret) > 200;
DELETE FROM public.staff_push_subscription WHERE pg_catalog.char_length(endpoint) > 2000 OR pg_catalog.char_length(p256dh) > 200
   OR pg_catalog.char_length(auth_secret) > 200;
ALTER TABLE public.reservation_order_pending ADD CONSTRAINT reservation_order_pending_note_check
  CHECK (pg_catalog.char_length(note) <= 500) NOT VALID;
ALTER TABLE public.customer_push_subscription ADD CONSTRAINT customer_push_subscription_size_check
  CHECK (pg_catalog.char_length(endpoint) <= 2000 AND pg_catalog.char_length(p256dh) <= 200 AND pg_catalog.char_length(auth_secret) <= 200) NOT VALID;
ALTER TABLE public.staff_push_subscription ADD CONSTRAINT staff_push_subscription_size_check
  CHECK (pg_catalog.char_length(endpoint) <= 2000 AND pg_catalog.char_length(p256dh) <= 200 AND pg_catalog.char_length(auth_secret) <= 200) NOT VALID;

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
              WHERE NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id_business = p_id_business AND p.id = (x ->> 'id_product')::bigint
                                  AND p.is_active AND NOT p.is_deleted)) THEN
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

-- rpc/save_push_subscription.sql
CREATE OR REPLACE FUNCTION public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text, p_app text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  IF COALESCE(p_endpoint, '') = '' OR COALESCE(p_p256dh, '') = '' OR COALESCE(p_auth_secret, '') = '' OR p_language NOT IN ('en', 'ar', 'syr', 'ku')
     OR p_app IS NULL OR p_app NOT IN ('staff', 'customer')
     -- INPUT SIZE RULE (0083): the tables refuse it too; a real push address is a few hundred characters
     OR pg_catalog.char_length(p_endpoint) > 2000 OR pg_catalog.char_length(p_p256dh) > 200 OR pg_catalog.char_length(p_auth_secret) > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the push subscription is incomplete', NULL, NULL);
  END IF;
  IF p_app = 'staff' THEN
    SELECT * INTO l FROM public.fn_staff_login(NULL);
    DELETE FROM public.customer_push_subscription WHERE endpoint = p_endpoint;
    INSERT INTO public.staff_push_subscription (id_business, id_staff, endpoint, p256dh, auth_secret, language)
    VALUES (l.o_id_business, l.o_id_staff, p_endpoint, p_p256dh, p_auth_secret, p_language)
    ON CONFLICT (endpoint) DO UPDATE SET id_business = EXCLUDED.id_business, id_staff = EXCLUDED.id_staff, p256dh = EXCLUDED.p256dh,
      auth_secret = EXCLUDED.auth_secret, language = EXCLUDED.language;
  ELSE
    DELETE FROM public.staff_push_subscription WHERE endpoint = p_endpoint;
    INSERT INTO public.customer_push_subscription (id_customer, endpoint, p256dh, auth_secret, language)
    VALUES (public.fn_customer_login(), p_endpoint, p_p256dh, p_auth_secret, p_language)
    ON CONFLICT (endpoint) DO UPDATE SET id_customer = EXCLUDED.id_customer, p256dh = EXCLUDED.p256dh, auth_secret = EXCLUDED.auth_secret,
      language = EXCLUDED.language;
  END IF;
  RETURN pg_catalog.jsonb_build_object('saved', true);
END
$$;
