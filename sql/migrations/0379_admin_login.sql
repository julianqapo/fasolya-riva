-- 0379_admin_login
--
-- RUNS ON: cloud
-- WHAT:    The admin login (ADMIN LOGIN RULE): admin_user.id_auth_user may be empty until the admin first signs in; the
--          first admin, support@fasolya.com, not signed in yet; fn_admin_login (every admin function's first line: an admin
--          not switched off, signed in with an email code, and for a change a code from the last 10 minutes, under the
--          admin lock); fn_admin_text_ok (the email and reason check); and the first admin functions: admin_sign_in (links
--          the login by the email's code), admin_list_admins, admin_add_admin, admin_disable_admin, admin_list_alert_emails,
--          admin_add_alert_email, admin_remove_alert_email, admin_save_push_subscription, admin_remove_push_subscription.
-- WHY:     Owner, 2026-12-20: support@fasolya.com is the first admin, and an admin's changes need a fresh email code. A row
--          cannot be typed in by hand (SQL FIRST RULE), so this migration writes it, with no login: the first sign-in with
--          that mailbox's code links it.
-- SAFE:    id_auth_user only loses its NOT NULL (every row keeps its value). New functions only; nothing existing calls them.
-- MATCHES: sql/tables/admin_user.sql, sql/rpc/fn_admin_login.sql, sql/rpc/fn_admin_text_ok.sql, sql/rpc/admin_sign_in.sql,
--          sql/rpc/admin_list_admins.sql, sql/rpc/admin_add_admin.sql, sql/rpc/admin_disable_admin.sql,
--          sql/rpc/admin_list_alert_emails.sql, sql/rpc/admin_add_alert_email.sql, sql/rpc/admin_remove_alert_email.sql,
--          sql/rpc/admin_save_push_subscription.sql, sql/rpc/admin_remove_push_subscription.sql
-- TESTS:   sql_test/attack/118_admin_login.sql

ALTER TABLE public.admin_user ALTER COLUMN id_auth_user DROP NOT NULL;
-- the first admin (owner, 2026-12-20): linked to a login the first time support@fasolya.com signs in with its code
INSERT INTO public.admin_user (email) VALUES ('support@fasolya.com') ON CONFLICT (email) DO NOTHING;

-- sql/rpc/fn_admin_login.sql
CREATE FUNCTION public.fn_admin_login(p_change boolean)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_id bigint; v_amr jsonb;
BEGIN
  IF p_change THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(3, 0);   -- the admin lock: two admins switching each other off run one after the other
  END IF;
  SELECT id INTO v_id FROM public.admin_user WHERE id_auth_user = auth.uid() AND disabled_at IS NULL;
  IF auth.uid() IS NULL OR v_id IS NULL THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not an admin', NULL, NULL);
  END IF;
  v_amr := CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array' THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(v_amr) a WHERE a ->> 'method' = 'otp') THEN
    PERFORM public.fn_raise('EMAIL_LOGIN_NEEDED', 'an admin signs in with a code sent to the email', 'admin_user', v_id);
  END IF;
  IF p_change AND NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(v_amr) a
                               WHERE a ->> 'method' = 'otp' AND pg_catalog.jsonb_typeof(a -> 'timestamp') = 'number'
                                 AND (a ->> 'timestamp')::numeric >= pg_catalog.date_part('epoch', pg_catalog.now()) - 600) THEN
    PERFORM public.fn_raise('ADMIN_CODE_NEEDED', 'a change needs an email code from the last 10 minutes', 'admin_user', v_id);
  END IF;
  RETURN v_id;
END
$$;
ALTER FUNCTION public.fn_admin_login(boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_admin_login(boolean) FROM PUBLIC;

-- sql/rpc/fn_admin_text_ok.sql
CREATE FUNCTION public.fn_admin_text_ok(p_kind text, p_value text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(CASE p_kind
    WHEN 'email' THEN pg_catalog.char_length(pg_catalog.btrim(p_value)) <= 254
      AND pg_catalog.lower(pg_catalog.btrim(p_value)) ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
    WHEN 'reason' THEN pg_catalog.char_length(pg_catalog.btrim(p_value)) BETWEEN 3 AND 500
    ELSE false END, false)
$$;
ALTER FUNCTION public.fn_admin_text_ok(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_admin_text_ok(text, text) FROM PUBLIC;

-- sql/rpc/admin_sign_in.sql
CREATE FUNCTION public.admin_sign_in()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r record; v_uid uuid := auth.uid(); v_email text := pg_catalog.lower(pg_catalog.btrim(auth.jwt() ->> 'email'));
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(3, 0);
  SELECT id, email, disabled_at, id_auth_user INTO r FROM public.admin_user WHERE id_auth_user = v_uid;
  IF NOT FOUND THEN   -- not linked yet: the row of this email, waiting for its first sign-in
    SELECT id, email, disabled_at, id_auth_user INTO r FROM public.admin_user WHERE email = v_email AND id_auth_user IS NULL FOR UPDATE;
  END IF;
  IF v_uid IS NULL OR r.id IS NULL OR r.disabled_at IS NOT NULL THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not an admin', NULL, NULL);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array'
                                                                    THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
                  WHERE a ->> 'method' = 'otp') THEN
    PERFORM public.fn_raise('EMAIL_LOGIN_NEEDED', 'an admin signs in with a code sent to the email', 'admin_user', r.id);
  END IF;
  IF r.id_auth_user IS NULL THEN
    UPDATE public.admin_user SET id_auth_user = v_uid WHERE id = r.id;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', r.id, 'email', r.email);
END
$$;
ALTER FUNCTION public.admin_sign_in() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_sign_in() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_sign_in() TO authenticated;

-- sql/rpc/admin_list_admins.sql
CREATE FUNCTION public.admin_list_admins()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(false);
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', a.id, 'email', a.email, 'created_at', a.created_at,
            'disabled_at', a.disabled_at, 'signed_in', a.id_auth_user IS NOT NULL, 'me', a.id = v_me) ORDER BY a.email)
     FROM public.admin_user a), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_list_admins() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_admins() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_admins() TO authenticated;

-- sql/rpc/admin_add_admin.sql
CREATE FUNCTION public.admin_add_admin(p_email text, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); v_email text := pg_catalog.lower(pg_catalog.btrim(p_email)); r record; v_id bigint;
BEGIN
  IF NOT public.fn_admin_text_ok('email', p_email) OR NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an email, and a reason of 3 to 500 characters', 'admin_user', NULL);
  END IF;
  SELECT id, disabled_at INTO r FROM public.admin_user WHERE email = v_email FOR UPDATE;
  IF r.id IS NOT NULL AND r.disabled_at IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', r.id, 'already', true);
  ELSIF r.id IS NOT NULL THEN
    UPDATE public.admin_user SET disabled_at = NULL, id_auth_user = NULL WHERE id = r.id;
    v_id := r.id;
  ELSE
    INSERT INTO public.admin_user (email) VALUES (v_email) RETURNING id INTO v_id;
  END IF;
  INSERT INTO public.admin_action (id_admin_user, action, reason, details)
  VALUES (v_me, 'add_admin', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_admin_user', v_id));
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.admin_add_admin(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_add_admin(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_add_admin(text, text) TO authenticated;

-- sql/rpc/admin_disable_admin.sql
CREATE FUNCTION public.admin_disable_admin(p_id_admin_user bigint, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); r record;
BEGIN
  IF NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a reason of 3 to 500 characters', 'admin_user', p_id_admin_user);
  END IF;
  IF p_id_admin_user = v_me THEN
    PERFORM public.fn_raise('ADMIN_SELF', 'an admin cannot switch themself off', 'admin_user', v_me);
  END IF;
  SELECT id, disabled_at INTO r FROM public.admin_user WHERE id = p_id_admin_user FOR UPDATE;
  IF r.id IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such admin', 'admin_user', p_id_admin_user);
  END IF;
  IF r.disabled_at IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', r.id, 'already', true);
  END IF;
  UPDATE public.admin_user SET disabled_at = pg_catalog.now() WHERE id = r.id;
  DELETE FROM public.admin_push_subscription WHERE id_admin_user = r.id;
  INSERT INTO public.admin_action (id_admin_user, action, reason, details)
  VALUES (v_me, 'disable_admin', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_admin_user', r.id));
  RETURN pg_catalog.jsonb_build_object('id', r.id);
END
$$;
ALTER FUNCTION public.admin_disable_admin(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_disable_admin(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_disable_admin(bigint, text) TO authenticated;

-- sql/rpc/admin_list_alert_emails.sql
CREATE FUNCTION public.admin_list_alert_emails()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_admin_login(false);
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'email', e.email, 'added_at', e.added_at,
            'added_by', a.email) ORDER BY e.email)
     FROM public.admin_alert_email e JOIN public.admin_user a ON a.id = e.id_admin_user_added
    WHERE e.removed_at IS NULL), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_list_alert_emails() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_alert_emails() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_alert_emails() TO authenticated;

-- sql/rpc/admin_add_alert_email.sql
CREATE FUNCTION public.admin_add_alert_email(p_email text, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); v_email text := pg_catalog.lower(pg_catalog.btrim(p_email)); v_id bigint;
BEGIN
  IF NOT public.fn_admin_text_ok('email', p_email) OR NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an email, and a reason of 3 to 500 characters', 'admin_alert_email', NULL);
  END IF;
  SELECT id INTO v_id FROM public.admin_alert_email WHERE email = v_email AND removed_at IS NULL;
  IF v_id IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', v_id, 'already', true);
  END IF;
  INSERT INTO public.admin_alert_email (email, id_admin_user_added) VALUES (v_email, v_me) RETURNING id INTO v_id;
  INSERT INTO public.admin_action (id_admin_user, action, reason, details)
  VALUES (v_me, 'add_alert_email', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_admin_alert_email', v_id));
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.admin_add_alert_email(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_add_alert_email(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_add_alert_email(text, text) TO authenticated;

-- sql/rpc/admin_remove_alert_email.sql
CREATE FUNCTION public.admin_remove_alert_email(p_id_admin_alert_email bigint, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); r record;
BEGIN
  IF NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a reason of 3 to 500 characters', 'admin_alert_email', p_id_admin_alert_email);
  END IF;
  SELECT id, removed_at INTO r FROM public.admin_alert_email WHERE id = p_id_admin_alert_email FOR UPDATE;
  IF r.id IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such address', 'admin_alert_email', p_id_admin_alert_email);
  END IF;
  IF r.removed_at IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', r.id, 'already', true);
  END IF;
  UPDATE public.admin_alert_email SET removed_at = pg_catalog.now(), id_admin_user_removed = v_me WHERE id = r.id;
  INSERT INTO public.admin_action (id_admin_user, action, reason, details)
  VALUES (v_me, 'remove_alert_email', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_admin_alert_email', r.id));
  RETURN pg_catalog.jsonb_build_object('id', r.id);
END
$$;
ALTER FUNCTION public.admin_remove_alert_email(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_remove_alert_email(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_remove_alert_email(bigint, text) TO authenticated;

-- sql/rpc/admin_save_push_subscription.sql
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

-- sql/rpc/admin_remove_push_subscription.sql
CREATE FUNCTION public.admin_remove_push_subscription(p_endpoint text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(false); v_n integer;
BEGIN
  DELETE FROM public.admin_push_subscription WHERE endpoint = p_endpoint AND id_admin_user = v_me;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('removed', v_n > 0);
END
$$;
ALTER FUNCTION public.admin_remove_push_subscription(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_remove_push_subscription(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_remove_push_subscription(text) TO authenticated;
