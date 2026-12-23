-- save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text, p_app text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Saves where to send Web Push to this device, for the logged-in staff member or customer (CLAUDE.md section 8). The
--            same device saved again just moves to this login. p_app says which app asks ('staff' or 'customer'), because
--            one login can use both (ONE LOGIN TWO APPS RULE, 0080): the owner's login in the customer app gets customer
--            notifications ("your food is ready"), not the business's order alerts.
-- INPUTS:    the browser's push endpoint, its keys, the app language, the app ('staff' | 'customer')
-- OUTPUT:    {"saved": true}
-- TABLES:    staff_push_subscription or customer_push_subscription (upsert; an eleventh device takes the oldest one's place: their
--            trigger, 0394)
-- LOCKS:     the UNIQUE endpoint rule
-- CHECKS:    a staff login for 'staff' (fn_staff_login), a customer login for 'customer' (fn_customer_login); endpoint and keys
--            given and not too long (endpoint 2000, keys 200
--            characters, 0083), a known language and app (INVALID_VALUE); an address of a real push service (PUSH_UNSUPPORTED,
--            PUSH RULE point 9, 0394)
-- CALLED BY: both apps when push is turned on
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the person is taken from the login.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, CUSTOMER_INACTIVE, INVALID_VALUE, PUSH_UNSUPPORTED

CREATE FUNCTION public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text, p_app text)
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
ALTER FUNCTION public.save_push_subscription(text, text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.save_push_subscription(text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_push_subscription(text, text, text, text, text) TO authenticated;
