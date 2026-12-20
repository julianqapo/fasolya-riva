-- admin_add_admin(p_email text, p_reason text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   An admin adds another admin by email (ADMIN LOGIN RULE). The new admin signs in with a code sent to that email
--            (admin_sign_in links their login). An admin switched off or deleted before is on again (and on the list again,
--            0391), and must sign in again: their old login link is emptied, so an account made again for the same email
--            can be linked.
-- INPUTS:    p_email   the new admin's email
--            p_reason  why, kept on admin_action (3 to 500 characters)
-- OUTPUT:    {"id": <admin_user.id>} or, when that email is already an admin, {"id", "already": true} and nothing is saved
--            (a "Try again" after a lost answer, or two admins adding the same person: the same outcome, saved once)
-- TABLES:    admin_user (insert, or update: disabled_at, deleted_at, id_auth_user), admin_action (insert 'add_admin')
-- LOCKS:     the admin lock (fn_admin_login(true)), then the email's admin_user row FOR UPDATE
-- CHECKS:    an admin with a code from the last 10 minutes (fn_admin_login(true)); the email and the reason (INVALID_VALUE;
--            the tables' CHECKs hold the same, DATABASE IS THE GATE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login.
--            Its record is admin_action, not Log (no business).
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, ADMIN_CODE_NEEDED, INVALID_VALUE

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
    UPDATE public.admin_user SET disabled_at = NULL, deleted_at = NULL, id_auth_user = NULL WHERE id = r.id;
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
