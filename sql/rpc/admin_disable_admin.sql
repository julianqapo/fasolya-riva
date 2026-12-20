-- admin_disable_admin(p_id_admin_user bigint, p_reason text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   An admin switches another admin off (ADMIN LOGIN RULE): refused from their next call on, their devices get no
--            more alerts (their admin_push_subscription rows are deleted). Never oneself, so at least one admin is always
--            left: the one doing it. Why the admin lock matters here: two admins switching each other off at the same moment
--            run one after the other, and the second is no admin any more when its turn comes. Never support@fasolya.com
--            (ADMIN_KEPT, 0391; the table refuses it too): Fasolya's own mailbox is the one admin that can always get in.
-- INPUTS:    p_id_admin_user  the admin to switch off
--            p_reason         why, kept on admin_action (3 to 500 characters)
-- OUTPUT:    {"id"} or, when already switched off, {"id", "already": true} and nothing is saved
-- TABLES:    admin_user (update: disabled_at), admin_push_subscription (delete), admin_action (insert 'disable_admin')
-- LOCKS:     the admin lock (fn_admin_login(true)), then the admin_user row FOR UPDATE
-- CHECKS:    an admin with a code from the last 10 minutes; the reason (INVALID_VALUE); not oneself (ADMIN_SELF); the admin
--            exists (NOT_FOUND); not support@fasolya.com (ADMIN_KEPT)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login.
--            Its record is admin_action, not Log (no business).
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, ADMIN_CODE_NEEDED, INVALID_VALUE, ADMIN_SELF, NOT_FOUND, ADMIN_KEPT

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
  SELECT id, email, disabled_at INTO r FROM public.admin_user WHERE id = p_id_admin_user FOR UPDATE;
  IF r.id IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such admin', 'admin_user', p_id_admin_user);
  END IF;
  IF r.email = 'support@fasolya.com' THEN
    PERFORM public.fn_raise('ADMIN_KEPT', 'support@fasolya.com is never switched off or deleted', 'admin_user', r.id);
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
