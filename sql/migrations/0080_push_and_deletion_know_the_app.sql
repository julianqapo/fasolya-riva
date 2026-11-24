-- 0080_push_and_deletion_know_the_app
--
-- RUNS ON: cloud
-- WHAT:    save_push_subscription and remove_push_subscription take p_app ('staff' | 'customer') and use that table, instead
--          of guessing from the login (the old versions are dropped: no app was built yet, so nothing calls them).
--          delete_customer_account answers delete_login: false when the login's email owns a business, so the cloud API
--          keeps the Supabase login. ONE LOGIN TWO APPS RULE.
-- WHY:     Since 0079 one login can be a customer and an owner. Examples: the owner's login always looked like staff, so
--          Omar's phone would get his bakery's order alerts in the customer app and never "your food is ready"; and
--          deleting his customer account would delete his login, locking him out of his bakery.
-- MATCHES: sql/rpc/save_push_subscription.sql, sql/rpc/remove_push_subscription.sql, sql/rpc/delete_customer_account.sql;
--          sql/RULES.md ONE LOGIN TWO APPS RULE, CUSTOMER ACCOUNT DELETION RULE

DROP FUNCTION public.save_push_subscription(text, text, text, text);
DROP FUNCTION public.remove_push_subscription(text);

-- rpc/save_push_subscription.sql
CREATE FUNCTION public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text, p_app text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  IF COALESCE(p_endpoint, '') = '' OR COALESCE(p_p256dh, '') = '' OR COALESCE(p_auth_secret, '') = '' OR p_language NOT IN ('en', 'ar', 'syr', 'ku')
     OR p_app IS NULL OR p_app NOT IN ('staff', 'customer') THEN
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
ALTER FUNCTION public.save_push_subscription(text, text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.save_push_subscription(text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_push_subscription(text, text, text, text, text) TO authenticated;

-- rpc/remove_push_subscription.sql
CREATE FUNCTION public.remove_push_subscription(p_endpoint text, p_app text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_n integer; v_me uuid;
BEGIN
  IF p_app IS NULL OR p_app NOT IN ('staff', 'customer') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say which app: staff or customer', NULL, NULL);
  END IF;
  IF p_app = 'staff' THEN
    SELECT * INTO l FROM public.fn_staff_login(NULL);
    DELETE FROM public.staff_push_subscription WHERE endpoint = p_endpoint AND id_business = l.o_id_business AND id_staff = l.o_id_staff;
  ELSE
    v_me := public.fn_customer_login();
    DELETE FROM public.customer_push_subscription WHERE endpoint = p_endpoint AND id_customer = v_me;
  END IF;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('removed', v_n > 0);
END
$$;
ALTER FUNCTION public.remove_push_subscription(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_push_subscription(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_push_subscription(text, text) TO authenticated;

-- rpc/delete_customer_account.sql
CREATE OR REPLACE FUNCTION public.delete_customer_account()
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
  -- a wish someone already gifted expires too: a deleted account receives nothing, and the gifter is not charged
  UPDATE public.reservation_order_pending SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL,
         updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NOT NULL;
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
  -- ONE LOGIN TWO APPS RULE (0080): the same login may own a business (business.email is kept in lowercase); keep it then
  RETURN pg_catalog.jsonb_build_object('deleted', true, 'delete_login', NOT EXISTS (
    SELECT 1 FROM public.business WHERE email = pg_catalog.lower(auth.jwt() ->> 'email')));
END
$$;
