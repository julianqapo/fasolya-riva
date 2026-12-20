-- admin_alert_batch(p_limit integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   What the alert sender (cloud/functions/admin-alert-sender) must still send: alerts of the last day whose email
--            or push has not gone, oldest first, each with the words it needs (its kind, the business's name and link name,
--            the error code, how often), the addresses of admin_alert_email not removed, and every admin's device of
--            admin_push_subscription whose admin is not switched off. Never a business's data beyond its name.
--            Why only the last day: an alert nobody could send for a day (no email service) is old news; the bell still has it.
-- INPUTS:    p_limit  how many alerts (1 to 50)
-- OUTPUT:    [{id, kind, business, slug, ref, times, first_at, email (true while its email waits), push (true while its push
--            waits), emails: [address], devices: [{endpoint, p256dh, auth, language}]}]
-- TABLES:    admin_alert, business, admin_alert_email, admin_push_subscription, admin_user (read)
-- LOCKS:     none (reads only). Two senders at once could send one alert twice; check_admin_alerts wakes one every 5
--            minutes and a run takes seconds.
-- CHECKS:    a batch of 1 to 50 (INVALID_VALUE)
-- CALLED BY: cloud/functions/admin-alert-sender, as the database owner (SUPABASE_DB_URL)
-- ACCESS:    granted to nobody (ADMIN LOGIN RULE point 7). SECURITY DEFINER, owner fasolya_api, SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.admin_alert_batch(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_emails jsonb; v_devices jsonb;
BEGIN
  IF COALESCE(p_limit, 0) NOT BETWEEN 1 AND 50 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a batch holds 1 to 50', 'admin_alert', NULL); END IF;
  v_emails := COALESCE((SELECT pg_catalog.jsonb_agg(e.email ORDER BY e.id) FROM public.admin_alert_email e WHERE e.removed_at IS NULL), '[]'::jsonb);
  v_devices := COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', s.endpoint, 'p256dh', s.p256dh,
                   'auth', s.auth_secret, 'language', s.language) ORDER BY s.id)
                 FROM public.admin_push_subscription s JOIN public.admin_user u ON u.id = s.id_admin_user WHERE u.disabled_at IS NULL), '[]'::jsonb);
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', a.id, 'kind', a.kind, 'business', a.business,
            'slug', a.slug, 'ref', a.ref, 'times', a.times, 'first_at', a.first_at, 'email', a.email_sent_at IS NULL,
            'push', a.push_sent_at IS NULL, 'emails', v_emails, 'devices', v_devices) ORDER BY a.first_at, a.id)
    FROM (SELECT x.*, b.name::text AS business, b.organization_slug::text AS slug
            FROM public.admin_alert x LEFT JOIN public.business b ON b.id = x.id_business
           WHERE (x.email_sent_at IS NULL OR x.push_sent_at IS NULL) AND x.first_at > pg_catalog.now() - interval '1 day'
           ORDER BY x.first_at, x.id LIMIT p_limit) a), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_alert_batch(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_alert_batch(integer) FROM PUBLIC;
