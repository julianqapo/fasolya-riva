-- 0021_cloud_functions
--
-- RUNS ON: cloud
-- WHAT:    Every function and trigger that uses a cloud-only table: sign-up and the access token hook, the
--          customer's account, phones and addresses, joining and leaving a table, checkout and cancelling a
--          waiting order, gift wishes, customer chat and blocks, deleting an account, the customer's reads
--          (business, menu, bill, orders), the bill-closed cleanup and the debt-from-join check (two
--          cloud-only triggers on synced tables), cloud-mode approval, the local server's cloud steps, photo
--          upload confirmation, linking an app customer for credit, closing a business, push subscriptions.
-- WHY:     Customers only talk to the cloud (CLAUDE.md section 2); these tables never exist on a local
--          server (WHERE EACH TABLE EXISTS), so neither do the functions that use them.
-- MATCHES: sql/rpc/<name>.sql and sql/triggers/fn_reservation_discharge_joins.sql,
--          sql/triggers/fn_reservation_transaction_debt_join.sql

-- rpc/fn_discharge_join_row.sql
CREATE FUNCTION public.fn_discharge_join_row(p_id_business bigint, p_id_join_table bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint;
BEGIN
  UPDATE public.join_table SET is_discharged = true, discharged_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_join_table AND NOT is_discharged
   RETURNING id_customer, id_reservation INTO v_me, v_bill;
  IF v_me IS NULL THEN RETURN; END IF;
  DELETE FROM public.customer_chat_message m USING public.customer_chat c
   WHERE m.id_business = p_id_business AND c.id_business = m.id_business AND c.id = m.id_customer_chat
     AND v_me IN (c.id_customer_requester, c.id_customer_receiver);
  DELETE FROM public.customer_chat WHERE id_business = p_id_business AND v_me IN (id_customer_requester, id_customer_receiver);
  UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_customer = v_me AND id_reservation = v_bill
     AND is_gift_wish AND status = 'pending' AND id_customer_gifter IS NULL;
END
$$;
ALTER FUNCTION public.fn_discharge_join_row(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_row(bigint, bigint) FROM PUBLIC;

-- rpc/fn_discharge_join_tables.sql
CREATE FUNCTION public.fn_discharge_join_tables(p_id_business bigint, p_id_reservation bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j record;
BEGIN
  FOR j IN SELECT id FROM public.join_table WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(p_id_business, j.id);
  END LOOP;
  -- wishes this bill gifted, not approved yet: open again for someone else
  UPDATE public.reservation_order_pending SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation_gifter = p_id_reservation AND status = 'pending';
  -- wishes of this bill (the wisher left): expired, gifter cleared
  UPDATE public.reservation_order_pending SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND is_gift_wish AND status = 'pending';
  -- app orders already on this bill (approved locally, the cloud never heard it): approved
  UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at, updated_at = pg_catalog.now()
    FROM public.reservation_order ro
   WHERE p.id_business = p_id_business AND p.status = 'pending' AND ro.id_business = p.id_business
     AND ro.id_reservation_order_pending = p.id AND ro.id_reservation = p_id_reservation AND ro.id_staff IS NOT NULL;
  -- app orders still waiting on this bill and never put on it: expired ("Not served: the bill was closed first")
  UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND status = 'pending' AND NOT is_gift_wish;
END
$$;
ALTER FUNCTION public.fn_discharge_join_tables(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_tables(bigint, bigint) FROM PUBLIC;

-- triggers/fn_reservation_discharge_joins.sql
CREATE FUNCTION public.fn_reservation_discharge_joins()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.is_discharged AND (TG_OP = 'INSERT' OR NOT OLD.is_discharged) THEN
    PERFORM public.fn_discharge_join_tables(NEW.id_business, NEW.id);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_discharge_joins() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_discharge_joins() FROM PUBLIC;

CREATE TRIGGER trg_reservation_discharge_joins AFTER INSERT OR UPDATE ON public.reservation
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_discharge_joins();
ALTER TABLE public.reservation ENABLE ALWAYS TRIGGER trg_reservation_discharge_joins;

-- triggers/fn_reservation_transaction_debt_join.sql
CREATE FUNCTION public.fn_reservation_transaction_debt_join()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.join_table WHERE id_business = NEW.id_business
       AND id_reservation = NEW.id_reservation AND id_customer = v_app) THEN
    PERFORM public.fn_raise('DEBT_NEEDS_JOIN', 'this app customer did not join this bill', 'business_customer', NEW.id_business_customer);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_debt_join BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_join();

-- rpc/register_business.sql
CREATE FUNCTION public.register_business(p_name text, p_organization_slug text, p_timezone text, p_base_code text, p_base_symbol text,
  p_base_decimal_places integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_uid uuid := auth.uid(); v_email text; v_ok timestamptz; v_origin text; v_type bigint; v_id bigint;
BEGIN
  IF v_uid IS NULL OR auth.jwt() ? 'id_staff' THEN PERFORM public.fn_raise('NO_PERMISSION', 'log in first', NULL, NULL); END IF;
  SELECT u.email, u.email_confirmed_at INTO v_email, v_ok FROM auth.users u WHERE u.id = v_uid;
  IF v_email IS NULL OR v_ok IS NULL THEN PERFORM public.fn_raise('EMAIL_NOT_VERIFIED', 'confirm your email first', NULL, NULL); END IF;
  v_origin := COALESCE(NULLIF(pg_catalog.current_setting('request.headers', true), ''), '{}')::jsonb ->> 'origin';
  SELECT id INTO v_type FROM public.business_type
   WHERE name = pg_catalog.substring(COALESCE(v_origin, ''), '^https://([a-z]+)\.fasolya\.com$');
  IF v_type IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'sign up on your business type''s address', NULL, NULL); END IF;
  IF COALESCE(p_organization_slug, '') !~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$'
     OR p_organization_slug IN ('login', 'logout', 'signup', 'account', 'orders', 'settings', 'help', 'offline') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a link name of 3 to 40 lowercase letters, digits and hyphens', NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE organization_slug = p_organization_slug) THEN
    PERFORM public.fn_raise('SLUG_TAKEN', 'this link name is taken', 'business', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  IF pg_catalog.btrim(COALESCE(p_name, '')) = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)
     OR COALESCE(p_base_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_base_symbol, '')) = '' OR p_base_decimal_places NOT BETWEEN 0 AND 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name, time zone and base currency', NULL, NULL);
  END IF;
  INSERT INTO public.business (organization_slug, email, name, id_business_type, timezone, sync_type)
  VALUES (p_organization_slug, v_email, pg_catalog.btrim(p_name), v_type, p_timezone, 'cloud') RETURNING id INTO v_id;
  INSERT INTO public.currency (id_business, code, symbol, decimal_places, is_base)
  VALUES (v_id, p_base_code, p_base_symbol, p_base_decimal_places, true);
  RETURN pg_catalog.jsonb_build_object('id_business', v_id);
END
$$;
ALTER FUNCTION public.register_business(text, text, text, text, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_business(text, text, text, text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_business(text, text, text, text, text, integer) TO authenticated;

-- rpc/custom_access_token_hook.sql
CREATE FUNCTION public.custom_access_token_hook(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_email text := pg_catalog.lower(event -> 'claims' ->> 'email'); v_claims jsonb := event -> 'claims'; v_biz bigint; v_staff bigint;
BEGIN
  IF v_email LIKE '%@%.invalid' THEN
    SELECT s.id_business, s.id INTO v_biz, v_staff FROM public.staff s JOIN public.business b ON b.id = s.id_business
     WHERE b.organization_slug = pg_catalog.split_part(pg_catalog.split_part(v_email, '@', 2), '.invalid', 1)
       AND s.username = pg_catalog.split_part(v_email, '@', 1) AND s.is_active AND NOT s.is_deleted AND b.closed_at IS NULL;
  ELSE
    SELECT s.id_business, s.id INTO v_biz, v_staff FROM public.staff s JOIN public.business b ON b.id = s.id_business
     WHERE b.email = v_email AND s.is_admin AND b.closed_at IS NULL;
  END IF;
  v_claims := v_claims - 'id_business' - 'id_staff' - 'login_kind';
  IF v_staff IS NOT NULL THEN
    v_claims := v_claims || pg_catalog.jsonb_build_object('id_business', v_biz, 'id_staff', v_staff);
  END IF;
  RETURN pg_catalog.jsonb_set(event, '{claims}', v_claims);
END
$$;
ALTER FUNCTION public.custom_access_token_hook(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.custom_access_token_hook(jsonb) FROM PUBLIC;

-- rpc/register_customer.sql
CREATE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a nickname has at most 30 characters', NULL, NULL); END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, auth.jwt() ->> 'email', p_name, NULLIF(pg_catalog.btrim(p_nickname), ''))
  ON CONFLICT (id) DO NOTHING;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.register_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer(text, text) TO authenticated;

-- rpc/update_my_profile.sql
CREATE FUNCTION public.update_my_profile(p_name text, p_nickname text, p_theme_id text, p_color_mode public.color_mode)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 OR p_color_mode IS NULL OR pg_catalog.char_length(COALESCE(p_theme_id, '')) > 60 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the nickname, theme and mode', NULL, NULL);
  END IF;
  UPDATE public.customer SET name = p_name, nickname = NULLIF(pg_catalog.btrim(p_nickname), ''), theme_id = p_theme_id, color_mode = p_color_mode
   WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.update_my_profile(text, text, text, public.color_mode) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_my_profile(text, text, text, public.color_mode) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_my_profile(text, text, text, public.color_mode) TO authenticated;

-- rpc/add_contact.sql
CREATE FUNCTION public.add_contact(p_phone_number text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.btrim(COALESCE(p_phone_number, '')) = '' THEN PERFORM public.fn_raise('INVALID_VALUE', 'fill in the required fields', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  INSERT INTO public.customer_contact (id_customer, phone_number) VALUES (v_me, pg_catalog.btrim(p_phone_number)) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_contact(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_contact(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_contact(text) TO authenticated;

-- rpc/remove_contact.sql
CREATE FUNCTION public.remove_contact(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  DELETE FROM public.customer_contact WHERE id = p_id AND id_customer = v_me RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'not found', 'customer_contact', p_id); END IF;
  RETURN pg_catalog.jsonb_build_object('removed', true);
END
$$;
ALTER FUNCTION public.remove_contact(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_contact(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_contact(bigint) TO authenticated;

-- rpc/add_location.sql
CREATE FUNCTION public.add_location(p_province text, p_city text, p_street text, p_unit_number text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.btrim(COALESCE(p_city, '')) = '' OR pg_catalog.btrim(COALESCE(p_street, '')) = '' THEN PERFORM public.fn_raise('INVALID_VALUE', 'fill in the required fields', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  INSERT INTO public.customer_location (id_customer, province, city, street, unit_number) VALUES (v_me, p_province, p_city, p_street, p_unit_number) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_location(text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_location(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_location(text, text, text, text) TO authenticated;

-- rpc/remove_location.sql
CREATE FUNCTION public.remove_location(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  DELETE FROM public.customer_location WHERE id = p_id AND id_customer = v_me RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'not found', 'customer_location', p_id); END IF;
  RETURN pg_catalog.jsonb_build_object('removed', true);
END
$$;
ALTER FUNCTION public.remove_location(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_location(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_location(bigint) TO authenticated;

-- rpc/join_reservation.sql
CREATE FUNCTION public.join_reservation(p_id_business bigint, p_id_reservation bigint, p_join_token uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation AND join_token = p_join_token
     AND NOT is_discharged FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'This table is not open yet, or the code is wrong. Ask the waiter, or try again in a moment.', 'reservation', NULL);
  END IF;
  SELECT id INTO v_id FROM public.join_table WHERE id_business = p_id_business AND id_reservation = p_id_reservation
     AND id_customer = v_me AND NOT is_discharged;
  IF v_id IS NOT NULL THEN RETURN pg_catalog.jsonb_build_object('id_join_table', v_id, 'id_reservation', p_id_reservation); END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged ORDER BY id_business, id LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  INSERT INTO public.join_table (id_business, id_customer, id_reservation) VALUES (p_id_business, v_me, p_id_reservation) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id_join_table', v_id, 'id_reservation', p_id_reservation);
END
$$;
ALTER FUNCTION public.join_reservation(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.join_reservation(bigint, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.join_reservation(bigint, bigint, uuid) TO authenticated;

-- rpc/leave_table.sql
CREATE FUNCTION public.leave_table(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  SELECT id INTO v_id FROM public.join_table WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged;
  IF v_id IS NULL THEN RETURN pg_catalog.jsonb_build_object('left', false); END IF;
  PERFORM public.fn_discharge_join_row(p_id_business, v_id);
  RETURN pg_catalog.jsonb_build_object('left', true);
END
$$;
ALTER FUNCTION public.leave_table(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.leave_table(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.leave_table(bigint) TO authenticated;

-- rpc/checkout_order.sql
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
  PERFORM public.fn_block_on_lockdown(p_id_business);
  v_prev := public.fn_request_key_begin(p_id_business, p_request_key, 'checkout_order', pg_catalog.jsonb_build_object(
    'u', v_me, 'l', p_lines, 't', p_order_type, 'c', p_id_contact, 'a', p_id_customer_location));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF p_order_type IS NULL OR p_lines IS NULL OR pg_catalog.jsonb_typeof(p_lines) <> 'array' OR pg_catalog.jsonb_array_length(p_lines) = 0
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x WHERE COALESCE((x ->> 'quantity')::numeric, 0) <= 0) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose at least one item, each more than 0', NULL, NULL);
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
ALTER FUNCTION public.checkout_order(uuid, bigint, jsonb, public.order_type, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.checkout_order(uuid, bigint, jsonb, public.order_type, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.checkout_order(uuid, bigint, jsonb, public.order_type, bigint, bigint) TO authenticated;

-- rpc/cancel_pending_order.sql
CREATE FUNCTION public.cancel_pending_order(p_id_business bigint, p_order_group uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  UPDATE public.reservation_order_pending SET status = 'cancelled', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND order_group = p_order_group AND id_customer = v_me AND status = 'pending'
     AND id_customer_gifter IS NULL;
  GET DIAGNOSTICS v_id = ROW_COUNT;
  IF v_id = 0 THEN
    IF EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = p_id_business AND order_group = p_order_group
                 AND id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NOT NULL) THEN
      PERFORM public.fn_raise('WISH_ALREADY_GIFTED', 'It was already gifted and can''t be cancelled', 'reservation_order_pending', NULL);
    END IF;
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'This order can no longer be cancelled', 'reservation_order_pending', NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_pending_order(bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_pending_order(bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_pending_order(bigint, uuid) TO authenticated;

-- rpc/create_gift_wish.sql
CREATE FUNCTION public.create_gift_wish(p_id_business bigint, p_id_product bigint)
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
  PERFORM 1 FROM public.product WHERE id_business = p_id_business AND id = p_id_product AND is_active AND NOT is_deleted;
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
ALTER FUNCTION public.create_gift_wish(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_gift_wish(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_gift_wish(bigint, bigint) TO authenticated;

-- rpc/list_gift_wishes.sql
CREATE FUNCTION public.list_gift_wishes(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', w.id, 'nickname', c.nickname, 'id_product', w.id_product,
           'table_number', pl.number) ORDER BY w.id)
    FROM public.reservation_order_pending w
    JOIN public.customer c ON c.id = w.id_customer
    JOIN public.reservation r ON r.id_business = w.id_business AND r.id = w.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE w.id_business = p_id_business AND w.is_gift_wish AND w.status = 'pending' AND w.id_customer_gifter IS NULL
     AND w.id_reservation <> v_bill), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_gift_wishes(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_gift_wishes(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_gift_wishes(bigint) TO authenticated;

-- rpc/gift_wish.sql
CREATE FUNCTION public.gift_wish(p_id_business bigint, p_id_wish bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  UPDATE public.reservation_order_pending SET id_reservation_gifter = v_bill, id_customer_gifter = v_me, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_wish AND is_gift_wish AND status = 'pending' AND id_customer_gifter IS NULL
     AND id_reservation <> v_bill AND id_customer <> v_me
   RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('WISH_TAKEN', 'someone was faster, or this wish is no longer open', 'reservation_order_pending', p_id_wish); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.gift_wish(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.gift_wish(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.gift_wish(bigint, bigint) TO authenticated;

-- rpc/list_people_here.sql
CREATE FUNCTION public.list_people_here(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_join_table', j.id, 'nickname', c.nickname, 'table_number', pl.number)
           ORDER BY pl.number, j.id)
    FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer AND NOT c.is_deleted AND c.nickname IS NOT NULL
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE j.id_business = p_id_business AND NOT j.is_discharged AND j.id_customer <> v_me
     AND NOT EXISTS (SELECT 1 FROM public.customer_block b WHERE (b.id_customer_blocker = v_me AND b.id_customer_blocked = j.id_customer)
                                                         OR (b.id_customer_blocker = j.id_customer AND b.id_customer_blocked = v_me))), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_people_here(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_people_here(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_people_here(bigint) TO authenticated;

-- rpc/request_chat.sql
CREATE FUNCTION public.request_chat(p_id_business bigint, p_id_join_table bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint; v_other uuid; v_obill bigint;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  -- the person behind a join number (PERSON PICK RULE): open, here, on an open bill, with a nickname, no block either way
  SELECT j.id_customer, j.id_reservation INTO v_other, v_obill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer AND NOT c.is_deleted AND c.nickname IS NOT NULL
   WHERE j.id_business = p_id_business AND j.id = p_id_join_table AND NOT j.is_discharged AND j.id_customer <> v_me;
  IF v_other IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this person is not here', 'join_table', p_id_join_table); END IF;
  PERFORM 1 FROM public.customer WHERE id IN (v_me, v_other) ORDER BY id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.customer_block b WHERE (b.id_customer_blocker = v_me AND b.id_customer_blocked = v_other)
                                                  OR (b.id_customer_blocker = v_other AND b.id_customer_blocked = v_me)) THEN
    PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'this person isn''t available for chat', 'join_table', p_id_join_table);
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_chat WHERE id_business = p_id_business
               AND LEAST(id_customer_requester, id_customer_receiver) = LEAST(v_me, v_other)
               AND GREATEST(id_customer_requester, id_customer_receiver) = GREATEST(v_me, v_other)) THEN
    PERFORM public.fn_raise('CHAT_EXISTS', 'you already asked this person this visit', 'customer_chat', NULL);
  END IF;
  INSERT INTO public.customer_chat (id_business, id_customer_requester, id_customer_receiver, id_reservation_requester, id_reservation_receiver)
  VALUES (p_id_business, v_me, v_other, v_bill, v_obill) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.request_chat(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_chat(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_chat(bigint, bigint) TO authenticated;

-- rpc/answer_chat.sql
CREATE FUNCTION public.answer_chat(p_id_business bigint, p_id_customer_chat bigint, p_accept boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  UPDATE public.customer_chat SET status = CASE WHEN COALESCE(p_accept, false) THEN 'accepted'::public.chat_status ELSE 'declined'::public.chat_status END,
         answered_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_customer_chat AND id_customer_receiver = v_me AND status = 'requested'
   RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'no request to answer', 'customer_chat', p_id_customer_chat); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.answer_chat(bigint, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.answer_chat(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.answer_chat(bigint, bigint, boolean) TO authenticated;

-- rpc/send_chat_message.sql
CREATE FUNCTION public.send_chat_message(p_id_business bigint, p_id_customer_chat bigint, p_body text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_other uuid;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.char_length(COALESCE(p_body, '')) NOT BETWEEN 1 AND 1000 THEN PERFORM public.fn_raise('INVALID_VALUE', '1 to 1000 characters', NULL, NULL); END IF;
  SELECT CASE WHEN id_customer_requester = v_me THEN id_customer_receiver ELSE id_customer_requester END INTO v_other
    FROM public.customer_chat WHERE id_business = p_id_business AND id = p_id_customer_chat AND status = 'accepted'
     AND v_me IN (id_customer_requester, id_customer_receiver) FOR SHARE;
  IF v_other IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'chat not found', 'customer_chat', p_id_customer_chat); END IF;
  IF (SELECT pg_catalog.count(*) FROM public.join_table WHERE id_business = p_id_business AND id_customer IN (v_me, v_other) AND NOT is_discharged) < 2 THEN
    PERFORM public.fn_raise('NOT_SEATED', 'one of you has left', 'customer_chat', p_id_customer_chat);
  END IF;
  INSERT INTO public.customer_chat_message (id_business, id_customer_chat, id_customer_sender, body)
  VALUES (p_id_business, p_id_customer_chat, v_me, p_body) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.send_chat_message(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.send_chat_message(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.send_chat_message(bigint, bigint, text) TO authenticated;

-- rpc/block_customer.sql
CREATE FUNCTION public.block_customer(p_id_business bigint, p_id_join_table bigint, p_id_customer_chat bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint; v_other uuid; v_obill bigint;
BEGIN
  v_me := public.fn_customer_login();

  IF (p_id_join_table IS NULL) = (p_id_customer_chat IS NULL) THEN PERFORM public.fn_raise('INVALID_VALUE', 'pick one person', NULL, NULL); END IF;
  IF p_id_join_table IS NOT NULL THEN

  -- the person behind a join number (PERSON PICK RULE): open, here, on an open bill, with a nickname, no block either way
  SELECT j.id_customer, j.id_reservation INTO v_other, v_obill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer
   WHERE j.id_business = p_id_business AND j.id = p_id_join_table AND NOT j.is_discharged AND j.id_customer <> v_me;
  ELSE
    SELECT CASE WHEN id_customer_requester = v_me THEN id_customer_receiver ELSE id_customer_requester END INTO v_other
      FROM public.customer_chat WHERE id_business = p_id_business AND id = p_id_customer_chat AND v_me IN (id_customer_requester, id_customer_receiver);
  END IF;
  IF v_other IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this person is not here', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id IN (v_me, v_other) ORDER BY id FOR UPDATE;
  INSERT INTO public.customer_block (id_customer_blocker, id_customer_blocked) VALUES (v_me, v_other)
  ON CONFLICT (id_customer_blocker, id_customer_blocked) DO UPDATE SET created_at = public.customer_block.created_at RETURNING id INTO v_id;
  DELETE FROM public.customer_chat_message m USING public.customer_chat c
   WHERE c.id_business = m.id_business AND c.id = m.id_customer_chat
     AND LEAST(c.id_customer_requester, c.id_customer_receiver) = LEAST(v_me, v_other)
     AND GREATEST(c.id_customer_requester, c.id_customer_receiver) = GREATEST(v_me, v_other);
  DELETE FROM public.customer_chat WHERE LEAST(id_customer_requester, id_customer_receiver) = LEAST(v_me, v_other)
     AND GREATEST(id_customer_requester, id_customer_receiver) = GREATEST(v_me, v_other);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.block_customer(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.block_customer(bigint, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.block_customer(bigint, bigint, bigint) TO authenticated;

-- rpc/unblock_customer.sql
CREATE FUNCTION public.unblock_customer(p_id_customer_block bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  DELETE FROM public.customer_block WHERE id = p_id_customer_block AND id_customer_blocker = v_me RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'not found', 'customer_block', p_id_customer_block); END IF;
  RETURN pg_catalog.jsonb_build_object('removed', true);
END
$$;
ALTER FUNCTION public.unblock_customer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.unblock_customer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.unblock_customer(bigint) TO authenticated;

-- rpc/list_my_blocks.sql
CREATE FUNCTION public.list_my_blocks()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', b.id, 'nickname', c.nickname) ORDER BY b.id)
    FROM public.customer_block b LEFT JOIN public.customer c ON c.id = b.id_customer_blocked WHERE b.id_customer_blocker = v_me), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_blocks() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_blocks() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_blocks() TO authenticated;

-- rpc/delete_customer_account.sql
CREATE FUNCTION public.delete_customer_account()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  IF EXISTS (SELECT 1 FROM public.customer_order_tracking WHERE id_customer = v_me
               AND (status IS NULL OR status NOT IN ('delivered', 'picked_up', 'cancelled'))) THEN
    PERFORM public.fn_raise('ORDER_ACTIVE', 'You have an order in progress. You can delete your account once it is finished.', NULL, NULL);
  END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  UPDATE public.reservation_order_pending SET status = 'cancelled', updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NULL;
  UPDATE public.reservation_order_pending SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE id_customer_gifter = v_me AND status = 'pending';
  UPDATE public.reservation_order_pending SET delivery_phone = '[erased]', delivery_address = '[erased]'
   WHERE id_customer = v_me AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL);
  DELETE FROM public.customer_contact WHERE id_customer = v_me;
  DELETE FROM public.customer_location WHERE id_customer = v_me;
  DELETE FROM public.customer_block WHERE v_me IN (id_customer_blocker, id_customer_blocked);
  DELETE FROM public.customer_push_subscription WHERE id_customer = v_me;
  UPDATE public.customer SET name = NULL, email = NULL, nickname = NULL, theme_id = NULL, is_deleted = true, deleted_at = pg_catalog.now()
   WHERE id = v_me;
  RETURN pg_catalog.jsonb_build_object('deleted', true);
END
$$;
ALTER FUNCTION public.delete_customer_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_customer_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_customer_account() TO authenticated;

-- rpc/get_business.sql
CREATE FUNCTION public.get_business(p_organization_slug text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL)
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated;

-- rpc/get_menu.sql
CREATE FUNCTION public.get_menu(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'id_menu', p.id_menu, 'section', m.name, 'name', p.name,
           'unit', p.unit, 'price', pp.price, 'available', p.is_prepared OR p.item_left > 0,
           'photos', (SELECT COALESCE(pg_catalog.jsonb_agg(i.cloud_path ORDER BY i.is_main DESC, i.id), '[]'::jsonb) FROM public.product_img i
                       WHERE i.id_business = p.id_business AND i.id_product = p.id AND i.is_uploaded)) ORDER BY m.id, p.id)
    FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu AND NOT m.is_deleted
    JOIN public.product_price pp ON pp.id_business = p.id_business AND pp.id_product = p.id
   WHERE p.id_business = p_id_business AND p.is_active AND NOT p.is_deleted), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.get_menu(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_menu(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_menu(bigint) TO authenticated;

-- rpc/get_my_bill.sql
CREATE FUNCTION public.get_my_bill(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN RETURN NULL; END IF;
  RETURN (SELECT pg_catalog.jsonb_build_object('id_reservation', r.id, 'join_token', r.join_token, 'total', r.total, 'final_total', r.final_total,
           'paid', r.paid, 'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_product', x.id_product, 'quantity', x.q,
             'price', x.price_sell)) FROM (SELECT id_product, price_sell, SUM(quantity) q FROM public.reservation_order
             WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted GROUP BY id_product, price_sell) x), '[]'::jsonb))
            FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = v_bill);
END
$$;
ALTER FUNCTION public.get_my_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_bill(bigint) TO authenticated;

-- rpc/list_my_orders.sql
CREATE FUNCTION public.list_my_orders()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN pg_catalog.jsonb_build_object(
    'waiting', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', id_business, 'order_group', order_group, 'id', id,
       'id_product', id_product, 'quantity', quantity, 'status', status, 'rejected_reason', rejected_reason, 'is_gift_wish', is_gift_wish) ORDER BY id DESC)
       FROM public.reservation_order_pending WHERE id_customer = v_me AND created_at > pg_catalog.now() - interval '30 days'), '[]'::jsonb),
    'tracking', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', id_business, 'id', id, 'order_type', order_type,
       'status', status) ORDER BY id DESC) FROM public.customer_order_tracking WHERE id_customer = v_me), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.list_my_orders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_orders() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_orders() TO authenticated;

-- rpc/fn_server_login.sql
CREATE FUNCTION public.fn_server_login()
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_claims jsonb := auth.jwt(); v_biz bigint; v_server uuid;
BEGIN
  IF COALESCE(v_claims ->> 'login_kind', '') NOT IN ('sync', 'server') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a local server login', NULL, NULL);
  END IF;
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  PERFORM pg_catalog.pg_advisory_xact_lock(v_biz);
  SELECT id_local_server INTO v_server FROM public.business_sync WHERE id_business = v_biz;
  IF v_server IS NULL OR v_server::text <> COALESCE(v_claims ->> 'id_local_server', '') THEN
    PERFORM public.fn_raise('SERVER_REPLACED', 'this server is not the business''s active server', 'business_sync', v_biz);
  END IF;
  RETURN v_biz;
END
$$;
ALTER FUNCTION public.fn_server_login() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_server_login() FROM PUBLIC;

-- rpc/approve_online_order_cloud.sql
CREATE FUNCTION public.approve_online_order_cloud(p_order_group uuid, p_rejected jsonb DEFAULT '[]')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; f public.reservation_order_pending%ROWTYPE; v_lines jsonb; v_res jsonb := '{}'::jsonb; v_rej bigint[]; v_n integer;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  PERFORM 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id FOR UPDATE;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 OR EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group
       AND (status <> 'pending' OR (is_gift_wish AND id_customer_gifter IS NULL))) THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'this order was cancelled or handled already', 'reservation_order_pending', NULL);
  END IF;
  SELECT pg_catalog.array_agg((x ->> 'id')::bigint) INTO v_rej FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x WHERE pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '') THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'give a reason for each unticked item', 'reservation_order_pending', NULL);
  END IF;
  SELECT * INTO f FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id LIMIT 1;
  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity, 'note', note) ORDER BY id)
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

-- rpc/set_pending_order_status.sql
CREATE FUNCTION public.set_pending_order_status(p_items jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); x jsonb;
BEGIN
  FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_items, '[]')) LOOP
    IF x ->> 'status' NOT IN ('approved', 'rejected', 'expired') THEN PERFORM public.fn_raise('INVALID_VALUE', 'approved, rejected or expired', NULL, NULL); END IF;
    IF x ->> 'status' = 'rejected' AND pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '' THEN PERFORM public.fn_raise('NOTE_REQUIRED', 'a reject needs its reason', NULL, NULL); END IF;
    UPDATE public.reservation_order_pending
       SET status = (x ->> 'status')::public.pending_status,
           id_staff_approved = CASE WHEN x ->> 'status' <> 'expired' THEN (x ->> 'id_staff')::bigint END,
           approved_at = CASE WHEN x ->> 'status' <> 'expired' THEN COALESCE((x ->> 'approved_at')::timestamptz, pg_catalog.now()) END,
           rejected_reason = CASE WHEN x ->> 'status' = 'rejected' THEN x ->> 'reason' END,
           id_reservation_gifter = CASE WHEN x ->> 'status' = 'approved' THEN id_reservation_gifter END,
           id_customer_gifter = CASE WHEN x ->> 'status' = 'approved' THEN id_customer_gifter END,
           updated_at = pg_catalog.now()
     WHERE id_business = v_biz AND id = (x ->> 'id')::bigint AND status = 'pending';
  END LOOP;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'status', p.status))
    FROM public.reservation_order_pending p WHERE p.id_business = v_biz
     AND p.id IN (SELECT (y ->> 'id')::bigint FROM pg_catalog.jsonb_array_elements(COALESCE(p_items, '[]')) y)), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.set_pending_order_status(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_pending_order_status(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_pending_order_status(jsonb) TO authenticated;

-- rpc/read_bill_joins.sql
CREATE FUNCTION public.read_bill_joins(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(DISTINCT id_customer) FROM public.join_table
                    WHERE id_business = v_biz AND id_reservation = p_id_reservation), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.read_bill_joins(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.read_bill_joins(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.read_bill_joins(bigint) TO authenticated;

-- rpc/list_deleted_customers.sql
CREATE FUNCTION public.list_deleted_customers(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF p_id_business IS DISTINCT FROM v_biz THEN PERFORM public.fn_raise('NOT_FOUND', 'business not found', 'business', p_id_business); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(DISTINCT t.id_customer) FROM public.customer_order_tracking t
    JOIN public.customer c ON c.id = t.id_customer AND c.is_deleted
   WHERE t.id_business = v_biz AND t.status IN ('delivered', 'picked_up', 'cancelled')
     AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
     AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL)), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_deleted_customers(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_deleted_customers(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_deleted_customers(bigint) TO authenticated;

-- rpc/mark_product_image_uploaded.sql
CREATE FUNCTION public.mark_product_image_uploaded(p_id_product_img bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  SELECT cloud_path INTO v_old FROM (SELECT pg_catalog.to_jsonb(i.cloud_path) AS cloud_path FROM public.product_img i
    WHERE i.id_business = l.o_id_business AND i.id = p_id_product_img) s;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'photo not found', 'product_img', p_id_product_img); END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'products' AND o.name = v_old #>> '{}') THEN
    PERFORM public.fn_raise('NOT_FOUND', 'the file was not uploaded', 'product_img', p_id_product_img);
  END IF;
  UPDATE public.product_img SET is_uploaded = true WHERE id_business = l.o_id_business AND id = p_id_product_img;
  RETURN pg_catalog.jsonb_build_object('id', p_id_product_img);
END
$$;
ALTER FUNCTION public.mark_product_image_uploaded(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_product_image_uploaded(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_product_image_uploaded(bigint) TO authenticated;

-- rpc/find_or_create_app_business_customer.sql
CREATE FUNCTION public.find_or_create_app_business_customer(p_id_join_table bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  SELECT pg_catalog.jsonb_build_object('u', j.id_customer, 'n', COALESCE(c.name, c.nickname, 'App customer')) INTO v_old
    FROM public.join_table j LEFT JOIN public.customer c ON c.id = j.id_customer
   WHERE j.id_business = l.o_id_business AND j.id = p_id_join_table;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'join not found', 'join_table', p_id_join_table); END IF;
  SELECT id INTO v_id FROM public.business_customer WHERE id_business = l.o_id_business AND id_customer = (v_old ->> 'u')::uuid AND NOT is_deleted;
  IF v_id IS NULL THEN
    INSERT INTO public.business_customer (id_business, name, id_customer) VALUES (l.o_id_business, v_old ->> 'n', (v_old ->> 'u')::uuid) RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'insert', pg_catalog.jsonb_build_object('from_join', p_id_join_table), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.find_or_create_app_business_customer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.find_or_create_app_business_customer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_or_create_app_business_customer(bigint) TO authenticated;

-- rpc/close_business.sql
CREATE FUNCTION public.close_business()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  UPDATE public.business SET closed_at = pg_catalog.now() WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'switch the business to cloud mode first', 'business', l.o_id_business); END IF;
  RETURN pg_catalog.jsonb_build_object('closed', true);
END
$$;
ALTER FUNCTION public.close_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_business() TO authenticated;

-- rpc/save_push_subscription.sql
CREATE FUNCTION public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  IF COALESCE(p_endpoint, '') = '' OR COALESCE(p_p256dh, '') = '' OR COALESCE(p_auth_secret, '') = '' OR p_language NOT IN ('en', 'ar', 'syr', 'ku') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the push subscription is incomplete', NULL, NULL);
  END IF;
  IF auth.jwt() ? 'id_staff' THEN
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
ALTER FUNCTION public.save_push_subscription(text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.save_push_subscription(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_push_subscription(text, text, text, text) TO authenticated;

-- rpc/remove_push_subscription.sql
CREATE FUNCTION public.remove_push_subscription(p_endpoint text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_n integer;
BEGIN
  IF auth.jwt() ? 'id_staff' THEN
    SELECT * INTO l FROM public.fn_staff_login(NULL);
    DELETE FROM public.staff_push_subscription WHERE endpoint = p_endpoint AND id_business = l.o_id_business AND id_staff = l.o_id_staff;
  ELSE
    DELETE FROM public.customer_push_subscription WHERE endpoint = p_endpoint AND id_customer = public.fn_customer_login();
  END IF;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('removed', v_n > 0);
END
$$;
ALTER FUNCTION public.remove_push_subscription(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_push_subscription(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_push_subscription(text) TO authenticated;

-- Supabase objects these functions read (they exist only on Supabase; a plain Postgres test skips them).
DO $$
BEGIN
  IF pg_catalog.to_regclass('auth.users') IS NOT NULL THEN EXECUTE 'GRANT SELECT ON auth.users TO fasolya_api'; END IF;
  IF pg_catalog.to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'GRANT USAGE ON SCHEMA storage TO fasolya_api';
    EXECUTE 'GRANT SELECT ON storage.objects TO fasolya_api';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'supabase_auth_admin') THEN
    EXECUTE 'GRANT USAGE ON SCHEMA public TO supabase_auth_admin';
    EXECUTE 'GRANT EXECUTE ON FUNCTION public.custom_access_token_hook(jsonb) TO supabase_auth_admin';
    EXECUTE 'GRANT SELECT ON public.business, public.staff TO supabase_auth_admin';
  END IF;
END $$;
