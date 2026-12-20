-- admin_add_alert_email(p_email text, p_reason text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Adds an address to the alert emails (owner, 2026-12-20: "as much emails as I want"). It need not be an admin's.
-- INPUTS:    p_email   the address
--            p_reason  why, kept on admin_action (3 to 500 characters)
-- OUTPUT:    {"id"} or, when it already gets the emails, {"id", "already": true} and nothing is saved
-- TABLES:    admin_alert_email (insert), admin_action (insert 'add_alert_email')
-- LOCKS:     the admin lock (fn_admin_login(true)); the partial UNIQUE on the addresses not removed
-- CHECKS:    an admin with a code from the last 10 minutes; the email and the reason (INVALID_VALUE; the tables hold the same)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login.
--            Its record is admin_action, not Log (no business).
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, ADMIN_CODE_NEEDED, INVALID_VALUE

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
