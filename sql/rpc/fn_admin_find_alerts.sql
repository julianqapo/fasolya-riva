-- fn_admin_find_alerts() RETURNS integer
--
-- RUNS ON:   cloud only
-- PURPOSE:   The alert job's look (owner, 2026-12-20: "notifications in the app and by email"): every 5 minutes
--            (check_admin_alerts, pg_cron) it finds what Fasolya's team must hear about and writes one admin_alert row per
--            problem (ADMIN ALERT RULE, sql/RULES.md), never one per look:
--            - critical_error: rows of system_error_log with severity critical that reached the cloud in the last 24 hours
--              (received_at, never created_at), one alert per error code at one business (a customer's own account,
--              business 0, and a business the cloud does not know: none). Why received_at: a shop PC sends its rows when
--              its internet is back, with the moment they happened. Example: Riva's PC fails critically on Friday at 21:00
--              and is offline until Sunday at 10:00; read by created_at, the row was already older than 24 hours when it
--              arrived and was never alerted. The alert's first_at and last_at are when its rows reached the cloud;
--              the admin app's error table shows when they happened;
--            - shop_pc_silent: an open business's active shop PC has not reached the cloud for 30 minutes (OUT_OF_TOUCH);
--            - sync_stuck: its changes wait and do not arrive, or its switch was refused (STUCK, SWITCH_REFUSED), both
--              from fn_shop_pc_health, the same check as the owner's Shop PC card and the admin app's list;
--            - nightly_job_missed: an open cloud business whose nightly check (run_daily_jobs, every hour) has not done
--              yesterday by 03:00 in its own time zone, the business made over two days ago (a hybrid business's check runs
--              on its shop PC: sync_stuck and shop_pc_silent say when that PC is in trouble);
--            - push_not_sent: notifications of an open business waiting over 15 minutes in push_outbox that no device has
--              yet (push_outbox.sent_to empty: the push sender down, or every device's push service refusing). A row some
--              devices already have, waiting only for a device to try later (0402), is no alert (0403). Why: since 0402 such
--              a row stays unsent. Example: Sara's tablet has "Your order is ready", her old phone's push service is busy
--              for 20 minutes; every admin was told "push not sent" for Riva and looked for a sender that was not broken;
--            - backup_missing: no copy reported by the nightly backup (admin_record_backup) for 26 hours (ADMIN LOGIN RULE
--              point 7).
--            The same problem found again within the hour of its alert's last_at only moves that alert on: an error counts
--            up (times: every row since the alert began), a state only moves last_at, so a shop PC silent for two days is one
--            alert. Seen again after an hour of quiet, it is a new alert, so it is emailed again.
--            Example: a bug fails 500 times in an hour at Riva; one alert says INVALID_VALUE at Riva, 500 times, emailed once.
-- INPUTS:    none
-- OUTPUT:    how many alerts were added
-- TABLES:    admin_alert (insert, lock, update), system_error_log, business, business_sync (through fn_shop_pc_health),
--            daily_job_run, push_outbox, admin_backup_run (read)
-- LOCKS:     each alert it moves on (FOR UPDATE). Two looks at the same moment cannot both add the same problem: pg_cron runs
--            one at a time, and the job's whole look is one transaction under its own lock (pg_advisory_xact_lock(3, 1): LOCK BEFORE READ RULE).
-- CHECKS:    none: no login calls it
-- CALLED BY: check_admin_alerts (pg_cron, every 5 minutes)
-- ACCESS:    granted to nobody. SECURITY DEFINER, owner fasolya_api, SET search_path = ''.
-- ERRORS:    none of its own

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

  -- critical errors: one group per code at one business, by when they reached the cloud (received_at, the cloud's own
  -- clock), so a shop PC's row sent a day late is still alerted
  FOR g IN
    SELECT b.id AS id_business, pg_catalog.left(pg_catalog.regexp_replace(e.error_code, '[^A-Za-z0-9_.:-]', '_', 'g'), 100) AS ref,
           pg_catalog.array_agg(e.received_at) AS at
      FROM public.system_error_log e LEFT JOIN public.business b ON b.id = e.id_business
     WHERE e.severity = 'critical' AND e.received_at > pg_catalog.now() - interval '24 hours'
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
     WHERE o.sent_at IS NULL AND b.closed_at IS NULL AND o.sent_to = '{}'::text[]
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
