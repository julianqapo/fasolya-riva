-- save_push_subscription_server(p_id_staff bigint, p_endpoint text, p_p256dh text, p_auth_secret text, p_language text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Push on a hybrid shop's tablets (CLAUDE.md section 8): a tablet working on the shop PC's address is logged in
--            with the shop PC's own login, which the cloud does not know, so it cannot call save_push_subscription itself.
--            The business's active shop PC checks that login on its own database (an active staff member of its business,
--            a login not out of date: fn_rls_staff_business) and passes the sign-up on for that staff member. The cloud
--            then sends that tablet "new online order" and "order done" like any other staff device.
--            Why the staff member is an input: the shop PC is the only one that can check a login it signed, and it
--            already speaks for its business (it signs its staff's logins); it can name only its own business's staff.
--            Example: Riva's waiter turns on notifications on the kitchen tablet; at 21:00 an app order arrives while the
--            tablet's screen is off, and the tablet rings.
-- INPUTS:    the staff member (from the shop PC's check of the tablet's login); the browser's push endpoint and keys; the app
--            language
-- OUTPUT:    {"saved": true}
-- TABLES:    staff (read), staff_push_subscription (upsert), customer_push_subscription (delete: the same device moves to
--            this login, as save_push_subscription does)
-- LOCKS:     the business lock (fn_server_login); the UNIQUE endpoint rule
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); the business is hybrid (SYNC_NOT_HYBRID: a
--            cloud business's tablets use cloud logins); the staff member is of this business (NOT_FOUND) and active
--            (STAFF_INACTIVE); endpoint and keys given and not too long, a known language (INVALID_VALUE); an address of a real push
--            service (PUSH_UNSUPPORTED, PUSH RULE point 9, 0394)
-- CALLED BY: the shop PC program (shop-pc/server/src/cloud/push.ts), with its device token, when a tablet turns push on
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. No Log row: a
--            device's address for notifications, not a change to the business (P10 list).
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, SYNC_NOT_HYBRID, NOT_FOUND, STAFF_INACTIVE, INVALID_VALUE, PUSH_UNSUPPORTED

CREATE FUNCTION public.save_push_subscription_server(p_id_staff bigint, p_endpoint text, p_p256dh text, p_auth_secret text, p_language text)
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
ALTER FUNCTION public.save_push_subscription_server(bigint, text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.save_push_subscription_server(bigint, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_push_subscription_server(bigint, text, text, text, text) TO authenticated;
