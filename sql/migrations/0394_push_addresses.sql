-- 0394_push_addresses
--
-- RUNS ON: cloud
-- WHAT:    Where notifications may be sent (PUSH RULE point 9):
--          - fn_push_address_ok: an address is one of a real push service (Google, Mozilla, Apple, Windows), over https;
--          - save_push_subscription, save_push_subscription_server and admin_save_push_subscription refuse any other
--            (PUSH_UNSUPPORTED), and the three push tables too (<table>_address_check, NOT VALID);
--          - fn_push_keep_ten_devices: a customer or staff member keeps at most 10 devices; one more takes the oldest one's place.
-- WHY:     Security review, 2026-12-22: only "not empty, at most 2000 characters" was checked. A customer could save thousands of
--          addresses of somebody else's site and trigger one notification to themselves: the cloud posted to all of them at once
--          and waited for answers, tried again every 2 minutes for a day, and other restaurants' "new order" notifications of the
--          same batch waited behind them.
-- SAFE:    Rows that break the rules are repaired first (SAFE CONSTRAINT RULE): an address of no push service never received
--          anything, so it is removed, and a person's devices past their newest 10 (counted 2026-12-22: none of either on
--          production or development). The functions keep their inputs and outputs. The tables are cloud only, so no shop's sync
--          is touched; a shop PC passes a tablet's address on as before.
-- MATCHES: sql/rpc/fn_push_address_ok.sql, sql/triggers/fn_push_keep_ten_devices.sql, sql/tables/customer_push_subscription.sql,
--          sql/tables/staff_push_subscription.sql, sql/tables/admin_push_subscription.sql, sql/rpc/save_push_subscription.sql,
--          sql/rpc/save_push_subscription_server.sql, sql/rpc/admin_save_push_subscription.sql
-- TESTS:   sql_test/attack/127_push_addresses.sql

-- sql/rpc/fn_push_address_ok.sql
CREATE FUNCTION public.fn_push_address_ok(p_endpoint text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(p_endpoint ~ ('^https://(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.services\.mozilla\.com'
    || '|([a-z0-9-]+\.)*push\.apple\.com|([a-z0-9-]+\.)+notify\.windows\.com)(:443)?/'), false)
$$;
ALTER FUNCTION public.fn_push_address_ok(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_push_address_ok(text) FROM PUBLIC;

-- the rows that break the rules, before the rules
DELETE FROM public.customer_push_subscription WHERE NOT public.fn_push_address_ok(endpoint);
DELETE FROM public.staff_push_subscription WHERE NOT public.fn_push_address_ok(endpoint);
DELETE FROM public.admin_push_subscription WHERE NOT public.fn_push_address_ok(endpoint);
DELETE FROM public.customer_push_subscription d USING (
  SELECT id, row_number() OVER (PARTITION BY id_customer ORDER BY id DESC) AS n FROM public.customer_push_subscription) k
 WHERE k.id = d.id AND k.n > 10;
DELETE FROM public.staff_push_subscription d USING (
  SELECT id_business, id, row_number() OVER (PARTITION BY id_business, id_staff ORDER BY id DESC) AS n FROM public.staff_push_subscription) k
 WHERE k.id_business = d.id_business AND k.id = d.id AND k.n > 10;

-- the three tables
ALTER TABLE public.customer_push_subscription ADD CONSTRAINT customer_push_subscription_address_check
  CHECK (public.fn_push_address_ok(endpoint)) NOT VALID;
ALTER TABLE public.staff_push_subscription ADD CONSTRAINT staff_push_subscription_address_check
  CHECK (public.fn_push_address_ok(endpoint)) NOT VALID;
ALTER TABLE public.admin_push_subscription ADD CONSTRAINT admin_push_subscription_address_check
  CHECK (public.fn_push_address_ok(endpoint)) NOT VALID;

-- sql/triggers/fn_push_keep_ten_devices.sql
CREATE FUNCTION public.fn_push_keep_ten_devices()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_TABLE_NAME = 'customer_push_subscription' THEN
    PERFORM 1 FROM public.customer WHERE id = NEW.id_customer FOR NO KEY UPDATE;
    DELETE FROM public.customer_push_subscription d
     WHERE d.id_customer = NEW.id_customer AND d.id <> NEW.id
       AND d.id NOT IN (SELECT k.id FROM public.customer_push_subscription k
                         WHERE k.id_customer = NEW.id_customer AND k.id <> NEW.id ORDER BY k.id DESC LIMIT 9);
  ELSE
    PERFORM 1 FROM public.staff WHERE id_business = NEW.id_business AND id = NEW.id_staff FOR NO KEY UPDATE;
    DELETE FROM public.staff_push_subscription d
     WHERE d.id_business = NEW.id_business AND d.id_staff = NEW.id_staff AND d.id <> NEW.id
       AND d.id NOT IN (SELECT k.id FROM public.staff_push_subscription k
                         WHERE k.id_business = NEW.id_business AND k.id_staff = NEW.id_staff AND k.id <> NEW.id ORDER BY k.id DESC LIMIT 9);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_push_keep_ten_devices() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_push_keep_ten_devices() FROM PUBLIC;
CREATE TRIGGER trg_customer_push_subscription_keep_ten AFTER INSERT OR UPDATE OF id_customer ON public.customer_push_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_push_keep_ten_devices();
CREATE TRIGGER trg_staff_push_subscription_keep_ten AFTER INSERT OR UPDATE OF id_business, id_staff ON public.staff_push_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_push_keep_ten_devices();

-- sql/rpc/save_push_subscription.sql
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
  -- PUSH RULE point 9 (0394): only a real push service's address (the table refuses it too)
  IF NOT public.fn_push_address_ok(p_endpoint) THEN
    PERFORM public.fn_raise('PUSH_UNSUPPORTED', 'this address is not one of a known push service', NULL, NULL);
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

-- sql/rpc/save_push_subscription_server.sql
CREATE OR REPLACE FUNCTION public.save_push_subscription_server(p_id_staff bigint, p_endpoint text, p_p256dh text, p_auth_secret text, p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s record;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets turn push on with their own cloud login', 'business', v_biz);
  END IF;
  IF COALESCE(p_endpoint, '') = '' OR COALESCE(p_p256dh, '') = '' OR COALESCE(p_auth_secret, '') = '' OR p_language IS NULL
     OR p_language NOT IN ('en', 'ar', 'syr', 'ku')
     -- INPUT SIZE RULE (0083): the table refuses it too; a real push address is a few hundred characters
     OR pg_catalog.char_length(p_endpoint) > 2000 OR pg_catalog.char_length(p_p256dh) > 200 OR pg_catalog.char_length(p_auth_secret) > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the push subscription is incomplete', NULL, NULL);
  END IF;
  -- PUSH RULE point 9 (0394): only a real push service's address (the table refuses it too)
  IF NOT public.fn_push_address_ok(p_endpoint) THEN
    PERFORM public.fn_raise('PUSH_UNSUPPORTED', 'this address is not one of a known push service', NULL, NULL);
  END IF;
  SELECT is_active, is_deleted INTO s FROM public.staff WHERE id_business = v_biz AND id = p_id_staff;
  IF NOT FOUND OR s.is_deleted THEN PERFORM public.fn_raise('NOT_FOUND', 'no such staff member', 'staff', p_id_staff); END IF;
  IF NOT s.is_active THEN PERFORM public.fn_raise('STAFF_INACTIVE', 'this staff member is switched off', 'staff', p_id_staff); END IF;
  DELETE FROM public.customer_push_subscription WHERE endpoint = p_endpoint;
  INSERT INTO public.staff_push_subscription (id_business, id_staff, endpoint, p256dh, auth_secret, language)
  VALUES (v_biz, p_id_staff, p_endpoint, p_p256dh, p_auth_secret, p_language)
  ON CONFLICT (endpoint) DO UPDATE SET id_business = EXCLUDED.id_business, id_staff = EXCLUDED.id_staff, p256dh = EXCLUDED.p256dh,
    auth_secret = EXCLUDED.auth_secret, language = EXCLUDED.language;
  RETURN pg_catalog.jsonb_build_object('saved', true);
END
$$;

-- sql/rpc/admin_save_push_subscription.sql
CREATE OR REPLACE FUNCTION public.admin_save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(false);
BEGIN
  IF COALESCE(p_endpoint, '') = '' OR COALESCE(p_p256dh, '') = '' OR COALESCE(p_auth_secret, '') = ''
     OR p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku')
     OR pg_catalog.char_length(p_endpoint) > 2000 OR pg_catalog.char_length(p_p256dh) > 200 OR pg_catalog.char_length(p_auth_secret) > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the push subscription is incomplete', 'admin_push_subscription', NULL);
  END IF;
  -- PUSH RULE point 9 (0394): only a real push service's address (the table refuses it too)
  IF NOT public.fn_push_address_ok(p_endpoint) THEN
    PERFORM public.fn_raise('PUSH_UNSUPPORTED', 'this address is not one of a known push service', 'admin_push_subscription', NULL);
  END IF;
  INSERT INTO public.admin_push_subscription (id_admin_user, endpoint, p256dh, auth_secret, language)
  VALUES (v_me, p_endpoint, p_p256dh, p_auth_secret, p_language)
  ON CONFLICT (endpoint) DO UPDATE SET id_admin_user = EXCLUDED.id_admin_user, p256dh = EXCLUDED.p256dh,
    auth_secret = EXCLUDED.auth_secret, language = EXCLUDED.language;
  RETURN pg_catalog.jsonb_build_object('saved', true);
END
$$;
