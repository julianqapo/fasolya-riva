-- admin_alert_done(p_id bigint, p_email_sent boolean, p_push_sent boolean, p_gone text[]) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   The alert sender says what went for one alert: its email (to every address, or there was none to send to),
--            its push (to every device that took it, or there was none), and which devices the push service says are gone,
--            which are forgotten (admin_push_subscription may be hard-deleted then: SOFT-DELETE RULE). Email and push are
--            marked apart, so a failed email is tried again on the next wake while the push is not sent twice.
--            Example: the email service is down at 21:10; the push goes at once, the email at 21:15.
-- INPUTS:    p_id          the alert
--            p_email_sent  its email went (or nobody to email)
--            p_push_sent   its push went (or no device)
--            p_gone        device addresses the push service says no longer exist (at most 500)
-- OUTPUT:    true when the alert was there
-- TABLES:    admin_alert (update email_sent_at, push_sent_at), admin_push_subscription (delete the gone)
-- LOCKS:     the alert (one UPDATE ... WHERE ... IS NULL: a second report changes nothing)
-- CHECKS:    an alert, both answers, at most 500 gone devices (INVALID_VALUE)
-- CALLED BY: cloud/functions/admin-alert-sender, as the database owner
-- ACCESS:    granted to nobody (ADMIN LOGIN RULE point 7). SECURITY DEFINER, owner fasolya_api, SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.admin_alert_done(p_id bigint, p_email_sent boolean, p_push_sent boolean, p_gone text[])
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_id IS NULL OR p_email_sent IS NULL OR p_push_sent IS NULL OR COALESCE(pg_catalog.cardinality(p_gone), 0) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which alert, what went, and at most 500 gone devices', 'admin_alert', p_id);
  END IF;
  IF COALESCE(pg_catalog.cardinality(p_gone), 0) > 0 THEN
    DELETE FROM public.admin_push_subscription WHERE endpoint = ANY (p_gone);
  END IF;
  UPDATE public.admin_alert SET email_sent_at = CASE WHEN p_email_sent THEN COALESCE(email_sent_at, pg_catalog.now()) ELSE email_sent_at END,
                                push_sent_at = CASE WHEN p_push_sent THEN COALESCE(push_sent_at, pg_catalog.now()) ELSE push_sent_at END
   WHERE id = p_id;
  RETURN FOUND;
END
$$;
ALTER FUNCTION public.admin_alert_done(bigint, boolean, boolean, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_alert_done(bigint, boolean, boolean, text[]) FROM PUBLIC;
