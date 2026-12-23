-- admin_save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Turns alert notifications on for this device of the signed-in admin (owner, 2026-12-20: "notification on the
--            app as well"). A device another admin used before is moved to this one.
-- INPUTS:    the browser's push endpoint and keys, the app language
-- OUTPUT:    {"saved": true}
-- TABLES:    admin_push_subscription (insert, or update by endpoint)
-- LOCKS:     the UNIQUE endpoint rule
-- CHECKS:    an admin (fn_admin_login(false): a device setting, not a change to the system); endpoint and keys given and not
--            too long (endpoint 2000, keys 200), a known language (INVALID_VALUE); an address of a real push service
--            (PUSH_UNSUPPORTED, PUSH RULE point 9, 0394); the table holds the same
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login.
--            Device state, no admin_action row.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE, PUSH_UNSUPPORTED

CREATE FUNCTION public.admin_save_push_subscription(p_endpoint text, p_p256dh text, p_auth_secret text, p_language text)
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
ALTER FUNCTION public.admin_save_push_subscription(text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_save_push_subscription(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_save_push_subscription(text, text, text, text) TO authenticated;
