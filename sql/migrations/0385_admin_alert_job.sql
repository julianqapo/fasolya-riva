-- 0385_admin_alert_job
--
-- RUNS ON: cloud
-- WHAT:    The admin alert job (ADMIN ALERT RULE): fn_admin_find_alerts writes one admin_alert per problem (a critical
--          error, a silent shop PC, a stuck sync, a missed nightly check, notifications not sent, no backup), and
--          check_admin_alerts, every 5 minutes by pg_cron, runs it and wakes the alert sender (admin-alert-sender) through
--          pg_net when an alert waits for its email or push. admin_alert_batch and admin_alert_done are the sender's
--          (granted to nobody). admin_alert's business rule now lets a critical error be of no business (a customer's own
--          account, written with business 0).
-- WHY:     Owner, 2026-12-20: the admin app tells Fasolya's team in the app and by email, to as many addresses as wanted.
-- SAFE:    New functions and a job. The business CHECK is replaced by a looser one, added NOT VALID: every saved row already
--          meets it (the old rule is stricter). No row changes.
-- MATCHES: sql/tables/admin_alert.sql, sql/rpc/fn_admin_find_alerts.sql, sql/rpc/check_admin_alerts.sql,
--          sql/rpc/admin_alert_batch.sql, sql/rpc/admin_alert_done.sql
-- TESTS:   sql_test/attack/124_admin_alerts.sql

ALTER TABLE public.admin_alert DROP CONSTRAINT admin_alert_business_check;
-- a critical error may be of no business; every other kind but backup_missing is of one
ALTER TABLE public.admin_alert ADD CONSTRAINT admin_alert_business_check
  CHECK (kind = 'critical_error' OR (id_business IS NULL) = (kind = 'backup_missing')) NOT VALID;

-- sql/rpc/fn_admin_find_alerts.sql
CREATE FUNCTION public.fn_admin_find_alerts()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE g record; l public.admin_alert%ROWTYPE; v_added integer := 0;
BEGIN
  -- one look at a time, also a hand-run one beside pg_cron's: the admin key space (3), this job's own number (1)
  PERFORM pg_catalog.pg_advisory_xact_lock(3, 1);

  -- critical errors: one group per code at one business
  FOR g IN
    SELECT b.id AS id_business, pg_catalog.left(pg_catalog.regexp_replace(e.error_code, '[^A-Za-z0-9_.:-]', '_', 'g'), 100) AS ref,
           pg_catalog.array_agg(e.created_at) AS at
      FROM public.system_error_log e LEFT JOIN public.business b ON b.id = e.id_business
     WHERE e.severity = 'critical' AND e.created_at > pg_catalog.now() - interval '24 hours' AND e.created_at <= pg_catalog.now()
       AND COALESCE(e.error_code, '') <> ''
     GROUP BY 1, 2
  LOOP
    SELECT * INTO l FROM public.admin_alert a
     WHERE a.kind = 'critical_error' AND a.id_business IS NOT DISTINCT FROM g.id_business AND a.ref = g.ref
     ORDER BY a.last_at DESC, a.id DESC LIMIT 1 FOR UPDATE;
    IF l.id IS NOT NULL AND l.last_at > pg_catalog.now() - interval '1 hour' THEN
      -- the rows since its last look are added: an alert running for days keeps counting past the 24 hours read here
      UPDATE public.admin_alert SET times = times + (SELECT pg_catalog.count(*) FROM pg_catalog.unnest(g.at) t WHERE t > l.last_at),
                                    last_at = (SELECT pg_catalog.max(t) FROM pg_catalog.unnest(g.at) t)
       WHERE id = l.id AND (SELECT pg_catalog.max(t) FROM pg_catalog.unnest(g.at) t) > l.last_at;
    ELSIF EXISTS (SELECT 1 FROM pg_catalog.unnest(g.at) t WHERE l.id IS NULL OR t > l.last_at) THEN
      INSERT INTO public.admin_alert (kind, id_business, ref, times, first_at, last_at)
      SELECT 'critical_error', g.id_business, g.ref, pg_catalog.count(*), pg_catalog.min(t), pg_catalog.max(t)
        FROM pg_catalog.unnest(g.at) t WHERE l.id IS NULL OR t > l.last_at;
      v_added := v_added + 1;
    END IF;
    l := NULL;
  END LOOP;

  -- states: a problem there now
  FOR g IN
    SELECT CASE h.sync_problem WHEN 'OUT_OF_TOUCH' THEN 'shop_pc_silent' ELSE 'sync_stuck' END AS kind, b.id AS id_business
      FROM public.business b CROSS JOIN LATERAL public.fn_shop_pc_health(b.id) h
     WHERE b.closed_at IS NULL AND h.sync_problem IN ('OUT_OF_TOUCH', 'STUCK', 'SWITCH_REFUSED')
    UNION ALL
    SELECT 'nightly_job_missed', b.id
      FROM public.business b LEFT JOIN public.daily_job_run d ON d.id_business = b.id
     WHERE b.closed_at IS NULL AND b.sync_type = 'cloud' AND b.created_at < pg_catalog.now() - interval '2 days'
       AND (pg_catalog.now() AT TIME ZONE b.timezone)::time >= time '03:00'
       AND COALESCE(d.last_day, '-infinity'::date) < public.fn_business_today(b.id) - 1
    UNION ALL
    SELECT DISTINCT 'push_not_sent', o.id_business
      FROM public.push_outbox o JOIN public.business b ON b.id = o.id_business
     WHERE o.sent_at IS NULL AND b.closed_at IS NULL
       AND o.created_at < pg_catalog.now() - interval '15 minutes' AND o.created_at > pg_catalog.now() - interval '1 day'
    UNION ALL
    SELECT 'backup_missing', NULL::bigint
     WHERE NOT EXISTS (SELECT 1 FROM public.admin_backup_run r WHERE r.finished_at > pg_catalog.now() - interval '26 hours')
  LOOP
    SELECT * INTO l FROM public.admin_alert a
     WHERE a.kind = g.kind AND a.id_business IS NOT DISTINCT FROM g.id_business
     ORDER BY a.last_at DESC, a.id DESC LIMIT 1 FOR UPDATE;
    IF l.id IS NOT NULL AND l.last_at > pg_catalog.now() - interval '1 hour' THEN
      UPDATE public.admin_alert SET last_at = pg_catalog.now() WHERE id = l.id;
    ELSE
      INSERT INTO public.admin_alert (kind, id_business) VALUES (g.kind, g.id_business);
      v_added := v_added + 1;
    END IF;
    l := NULL;
  END LOOP;
  RETURN v_added;
END
$$;
ALTER FUNCTION public.fn_admin_find_alerts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_admin_find_alerts() FROM PUBLIC;

-- sql/rpc/check_admin_alerts.sql
CREATE PROCEDURE public.check_admin_alerts()
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_url text; v_key text;
BEGIN
  PERFORM public.fn_admin_find_alerts();
  IF NOT EXISTS (SELECT 1 FROM public.admin_alert WHERE (email_sent_at IS NULL OR push_sent_at IS NULL)
                   AND first_at > pg_catalog.now() - interval '1 day') THEN
    RETURN;
  END IF;
  IF pg_catalog.to_regproc('net.http_post') IS NULL OR pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_url USING 'admin_alert_url';
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_key USING 'admin_alert_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_url, '{}'::jsonb, pg_catalog.jsonb_build_object('Content-Type', 'application/json', 'x-admin-alert-key', v_key);
END
$$;
ALTER PROCEDURE public.check_admin_alerts() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.check_admin_alerts() FROM PUBLIC;

-- sql/rpc/admin_alert_batch.sql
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

-- sql/rpc/admin_alert_done.sql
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

-- every 5 minutes, only where pg_cron is available (the Supabase projects; not the tests' database)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_available_extensions WHERE name = 'pg_cron') THEN
    CREATE EXTENSION IF NOT EXISTS pg_cron;
    PERFORM cron.schedule('fasolya-admin-alerts', '*/5 * * * *', 'CALL public.check_admin_alerts()');
  END IF;
END $$;
