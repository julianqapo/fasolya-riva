-- save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Saves where to send Web Push to this device, for the logged-in staff member or customer (CLAUDE.md section 8). The
--            same device saved again just moves to this login.
-- INPUTS:    the browser's push endpoint, its keys, the app language
-- OUTPUT:    {"saved": true}
-- TABLES:    staff_push_subscription or customer_push_subscription (upsert)
-- LOCKS:     the UNIQUE endpoint rule
-- CHECKS:    a staff or customer login; endpoint and keys given, a known language (INVALID_VALUE)
-- CALLED BY: both apps when push is turned on
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the person is taken from the login.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE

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
