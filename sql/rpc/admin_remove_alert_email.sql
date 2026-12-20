-- admin_remove_alert_email(p_id_admin_alert_email bigint, p_reason text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Stops the alert emails to one address. The row stays (removed_at, who removed it), so who got the alerts, and
--            until when, stays known (SOFT-DELETE RULE).
-- INPUTS:    p_id_admin_alert_email  the address's row
--            p_reason                why, kept on admin_action (3 to 500 characters)
-- OUTPUT:    {"id"} or, when already removed, {"id", "already": true} and nothing is saved
-- TABLES:    admin_alert_email (update: removed_at, id_admin_user_removed), admin_action (insert 'remove_alert_email')
-- LOCKS:     the admin lock (fn_admin_login(true)), then the row FOR UPDATE
-- CHECKS:    an admin with a code from the last 10 minutes; the reason (INVALID_VALUE); the row exists (NOT_FOUND)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login.
--            Its record is admin_action, not Log (no business).
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, ADMIN_CODE_NEEDED, INVALID_VALUE, NOT_FOUND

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
