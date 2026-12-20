-- 0388_admin_alerts_by_arrival
--
-- RUNS ON: cloud
-- WHAT:    fn_admin_find_alerts looks for critical errors by when they reached the cloud (system_error_log.received_at,
--          0387), no longer by created_at, the moment they happened on the shop PC. An alert's first_at and last_at are
--          now when its rows reached the cloud.
-- WHY:     Owner, 2026-12-20: a shop PC offline for more than a day sends its critical errors when its internet is back,
--          already older than the 24 hours the job reads, so they were never alerted (the old shortcut line in ADMIN ALERT
--          RULE). Example: Riva's PC fails critically on Friday at 21:00 and is offline until Sunday at 10:00; now the
--          10:05 look alerts it.
-- SAFE:    The function only; its output is unchanged. The rows saved before 0387 have received_at = created_at, so no old
--          error is alerted again.
-- MATCHES: sql/rpc/fn_admin_find_alerts.sql
-- TESTS:   sql_test/attack/124_admin_alerts.sql (S02, S09)

-- sql/rpc/fn_admin_find_alerts.sql
CREATE OR REPLACE FUNCTION public.fn_admin_find_alerts()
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
