-- 0403_push_new_first
--
-- RUNS ON: cloud
-- WHAT:    Three corrections to 0402 (a notification with a device to try later stays unsent), found by the review of it:
--          - push_batch takes a notification never tried before one waiting for another try, each group oldest first;
--          - push_later takes any number of devices that have the notification (0402: at most 500), and
--            push_outbox.sent_to holds any number (0402: at most 1000); no empty address, as before;
--          - fn_admin_find_alerts raises push_not_sent only for a row no device has yet (sent_to empty).
-- WHY:     Review, 2026-12-23:
--          - rows waiting for another try come again every 2 minutes for a day, and a device that does not answer costs
--            the sender 10 seconds; taken oldest first, they went ahead of every new notification of every business.
--            Example: Firefox's push service is down for an hour; Riva's 30 waiting orders were tried again every
--            2 minutes, and Adam Grill's new order rang minutes late;
--          - a row can go to more than 500 devices (every staff member's of a large business); push_later refused it,
--            nothing was noted, and all of them got the same notification again every 2 minutes;
--          - since 0402 a row stays unsent while one device is busy, so every admin was told "push not sent" for a
--            business whose notification had reached everyone else.
-- SAFE:    Functions and one CHECK made wider; no input or output changes. The CHECK is replaced, not only dropped: every
--          row that passed the old one passes the new one, so NOT VALID hides nothing. Cloud only: no shop's sync is touched.
-- MATCHES: sql/tables/push_outbox.sql, sql/rpc/push_batch.sql, sql/rpc/push_later.sql, sql/rpc/fn_admin_find_alerts.sql
-- TESTS:   sql_test/attack/36_push_outbox.sql (N31, N32), sql_test/attack/124_admin_alerts.sql (S04)

-- sql/tables/push_outbox.sql
ALTER TABLE public.push_outbox DROP CONSTRAINT push_outbox_sent_to_check;
ALTER TABLE public.push_outbox ADD CONSTRAINT push_outbox_sent_to_check
  CHECK (pg_catalog.array_position(sent_to, NULL) IS NULL) NOT VALID;

-- sql/rpc/push_later.sql
CREATE OR REPLACE FUNCTION public.push_later(p_id_business bigint, p_id bigint, p_handled text[], p_gone text[])
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_noted boolean;
BEGIN
  IF p_id_business IS NULL OR p_id IS NULL OR COALESCE(pg_catalog.cardinality(p_handled), 0) < 1
     OR pg_catalog.array_position(p_handled, NULL) IS NOT NULL OR COALESCE(pg_catalog.cardinality(p_gone), 0) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which notification, at least one device that has it, and at most 500 gone devices', NULL, NULL);
  END IF;
  -- each address once, however often it is reported
  UPDATE public.push_outbox o
     SET sent_to = ARRAY(SELECT DISTINCT e FROM pg_catalog.unnest(o.sent_to || p_handled) AS e ORDER BY e)
   WHERE o.id_business = p_id_business AND o.id = p_id AND o.sent_at IS NULL AND o.claimed_at IS NOT NULL;
  v_noted := FOUND;
  IF COALESCE(pg_catalog.cardinality(p_gone), 0) > 0 THEN
    DELETE FROM public.staff_push_subscription WHERE endpoint = ANY (p_gone);
    DELETE FROM public.customer_push_subscription WHERE endpoint = ANY (p_gone);
  END IF;
  RETURN v_noted;
END
$$;
ALTER FUNCTION public.push_later(bigint, bigint, text[], text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_later(bigint, bigint, text[], text[]) FROM PUBLIC;

-- sql/rpc/push_batch.sql
CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a batch holds 1 to 100', NULL, NULL); END IF;
  WITH taken AS (
    UPDATE public.push_outbox o SET claimed_at = pg_catalog.now()
      FROM (SELECT id_business, id, (claimed_at IS NOT NULL) AS again FROM public.push_outbox
             WHERE sent_at IS NULL AND created_at > pg_catalog.now() - interval '1 day'
               AND (claimed_at IS NULL OR claimed_at < pg_catalog.now() - interval '2 minutes')
             ORDER BY (claimed_at IS NOT NULL), created_at LIMIT p_limit FOR UPDATE SKIP LOCKED) w
     WHERE o.id_business = w.id_business AND o.id = w.id
    RETURNING o.*, w.again)
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id_business', t.id_business, 'id', t.id, 'event', t.event, 'audience', t.audience,
      'data', pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object('business', b.name) || CASE t.event
        WHEN 'online_order' THEN (SELECT pg_catalog.jsonb_build_object('order_type', p.order_type, 'lines', COUNT(*) OVER ())
                                    FROM public.reservation_order_pending p WHERE p.id_business = t.id_business AND p.order_group::text = t.ref LIMIT 1)
        WHEN 'order_done' THEN (SELECT pg_catalog.jsonb_build_object('bill', c.id_reservation, 'order_type', c.order_type)
                                  FROM public.order_status s JOIN public.customer_order_tracking c ON c.id_business = s.id_business AND c.id = s.id_customer_order_tracking
                                 WHERE s.id_business = t.id_business AND s.id::text = t.ref)
        WHEN 'order_cancelled' THEN (SELECT pg_catalog.jsonb_build_object('bill', c.id_reservation, 'order_type', c.order_type, 'reason', s.cancel_reason)
                                  FROM public.order_status s JOIN public.customer_order_tracking c ON c.id_business = s.id_business AND c.id = s.id_customer_order_tracking
                                 WHERE s.id_business = t.id_business AND s.id::text = t.ref)
        WHEN 'debt_question' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation, 'amount', rt.amount, 'currency', cu.code)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                  JOIN public.currency cu ON cu.id_business = rt.id_business AND cu.id = rt.id_currency
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        WHEN 'debt_request' THEN (SELECT pg_catalog.jsonb_build_object('amount', d.amount, 'currency', cu.code)
                                  FROM public.debt_request d JOIN public.currency cu ON cu.id_business = d.id_business AND cu.is_base
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        WHEN 'debt_denied' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        ELSE pg_catalog.jsonb_build_object('days', pg_catalog.split_part(t.ref, '/', 2)::integer)
      END),
      'devices', COALESCE(CASE WHEN t.audience = 'customer' THEN
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', cs.endpoint, 'p256dh', cs.p256dh, 'auth', cs.auth_secret, 'language', cs.language))
             FROM public.customer_push_subscription cs WHERE cs.id_customer = t.id_customer AND cs.endpoint <> ALL (t.sent_to))
        ELSE
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', ss.endpoint, 'p256dh', ss.p256dh, 'auth', ss.auth_secret, 'language', ss.language))
             FROM public.staff_push_subscription ss JOIN public.staff st ON st.id_business = ss.id_business AND st.id = ss.id_staff
            WHERE ss.id_business = t.id_business AND st.is_active AND NOT st.is_deleted AND ss.endpoint <> ALL (t.sent_to)
              AND (st.is_admin OR (t.audience = 'staff' AND CASE t.event
                    WHEN 'debt_denied' THEN public.fn_has_permission(st.id_business, st.id, 'take_payment')
                      OR public.fn_has_permission(st.id_business, st.id, 'manage_customers') OR public.fn_has_permission(st.id_business, st.id, 'corrections')
                    ELSE public.fn_has_permission(st.id_business, st.id, 'online_orders') END)))
        END, '[]'::jsonb)) ORDER BY t.again, t.created_at), '[]'::jsonb)
    INTO v
    FROM taken t JOIN public.business b ON b.id = t.id_business;
  RETURN v;
END
$$;
ALTER FUNCTION public.push_batch(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_batch(integer) FROM PUBLIC;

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
