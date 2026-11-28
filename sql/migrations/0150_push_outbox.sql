-- 0150_push_outbox
--
-- RUNS ON: cloud
-- WHAT:    PUSH RULE, built: the one queue of push notifications (push_outbox) and what fills and empties it:
--          - triggers queue each event of CLAUDE.md section 8: a new online order (staff), an order done (the customer and
--            staff) or cancelled (the customer), a debt question (the customer), a debt denied (the owner and the staff
--            who handle debts); the order-step and debt triggers also run for sync pushes, and a step synced more than 30
--            minutes late queues nothing;
--          - the hourly job queues the owner's reminders 7, 3 and 1 days before the paid time ends, and deletes rows sent
--            more than 7 days ago (push_outbox joins the SOFT-DELETE RULE's list);
--          - push_batch and push_done, for the push sender only (never granted to a login): take a batch with each row's
--            devices and text data, and mark a row sent with a compare-and-set, forgetting devices that are gone;
--          - wake_push_sender, every 10 seconds (pg_cron), asks the push sender to send through pg_net when a row waits;
--            its address and key are read from the project's Vault. pg_net is turned on here where Supabase offers it.
-- WHY:     Owner's decision, 2026-11-25 (PUSH RULE) and 2026-11-28 (build push now). Example: Sara orders a takeaway from
--          the app at 20:10; the waiter's tablet is locked in a pocket, and it rings "New online order" within seconds.
--          Without the queue, a hybrid kitchen's "Done" (reaching the cloud by sync, where normal triggers skip) would
--          tell the customer nothing.
-- SAFE:    a new table and new functions and triggers; the hourly job gains two steps. The triggers only insert into
--          push_outbox (ON CONFLICT DO NOTHING) and never raise, so no order, status, debt or sync push can fail because of
--          them. Without pg_net, the Vault secrets or pg_cron (the tests' database), nothing is sent and nothing breaks.
-- MATCHES: sql/tables/push_outbox.sql, sql/triggers/fn_reservation_order_pending_push.sql, sql/triggers/fn_order_status_push.sql,
--          sql/triggers/fn_debt_confirmation_push.sql, sql/rpc/fn_queue_paid_time_reminders.sql, sql/rpc/push_batch.sql,
--          sql/rpc/push_done.sql, sql/rpc/wake_push_sender.sql, sql/rpc/run_cloud_hourly_jobs.sql; sql/RULES.md PUSH RULE,
--          SOFT-DELETE RULE, SUBSCRIPTION RULE point 5; sql/INDEX.md

-- Supabase's pg_net, where it is offered (the tests' database has none; wake_push_sender then does nothing)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_available_extensions WHERE name = 'pg_net') THEN CREATE EXTENSION IF NOT EXISTS pg_net; END IF;
END $$;

CREATE TABLE public.push_outbox (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  event       varchar(20) NOT NULL,
  ref         text        NOT NULL,
  audience    varchar(10) NOT NULL,
  id_customer uuid        NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  claimed_at  timestamptz NULL,
  sent_at     timestamptz NULL,
  CONSTRAINT push_outbox_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT push_outbox_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT push_outbox_event_key UNIQUE (id_business, event, ref, audience),
  CONSTRAINT push_outbox_event_check CHECK (event IN ('online_order', 'order_done', 'order_cancelled', 'debt_question', 'debt_denied', 'paid_time_ends')),
  CONSTRAINT push_outbox_audience_check CHECK (audience IN ('staff', 'owner', 'customer')),
  CONSTRAINT push_outbox_customer_check CHECK ((audience = 'customer') = (id_customer IS NOT NULL)),
  CONSTRAINT push_outbox_ref_check CHECK (pg_catalog.char_length(ref) BETWEEN 1 AND 100),
  CONSTRAINT push_outbox_sent_check CHECK (sent_at IS NULL OR claimed_at IS NOT NULL)
);

-- the sender looks only at the rows still waiting, oldest first
CREATE INDEX push_outbox_waiting_idx ON public.push_outbox (created_at) WHERE sent_at IS NULL;

-- no login reads or writes it (PUSH RULE): RLS on with no policy, and no grant to authenticated
ALTER TABLE public.push_outbox ENABLE ROW LEVEL SECURITY;

CREATE FUNCTION public.fn_reservation_order_pending_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.push_outbox (id_business, event, ref, audience)
  VALUES (NEW.id_business, 'online_order', NEW.order_group::text, 'staff') ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_push() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_push AFTER INSERT ON public.reservation_order_pending
  FOR EACH ROW WHEN (NEW.status = 'pending' AND NOT NEW.is_gift_wish)
  EXECUTE FUNCTION public.fn_reservation_order_pending_push();

CREATE FUNCTION public.fn_order_status_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_customer uuid; v_event text := CASE NEW.status WHEN 'done' THEN 'order_done' ELSE 'order_cancelled' END;
BEGIN
  IF NEW.created_at < pg_catalog.now() - interval '30 minutes' THEN RETURN NULL; END IF;   -- late (synced after an outage)
  SELECT t.id_customer INTO v_customer FROM public.customer_order_tracking t
   WHERE t.id_business = NEW.id_business AND t.id = NEW.id_customer_order_tracking;
  IF v_customer IS NOT NULL THEN
    INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer)
    VALUES (NEW.id_business, v_event, NEW.id::text, 'customer', v_customer) ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  END IF;
  IF NEW.status = 'done' THEN
    INSERT INTO public.push_outbox (id_business, event, ref, audience)
    VALUES (NEW.id_business, v_event, NEW.id::text, 'staff') ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_order_status_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_order_status_push() FROM PUBLIC;
CREATE TRIGGER trg_order_status_push AFTER INSERT ON public.order_status
  FOR EACH ROW WHEN (NEW.status IN ('done', 'cancelled'))
  EXECUTE FUNCTION public.fn_order_status_push();

CREATE FUNCTION public.fn_debt_confirmation_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer)
    VALUES (NEW.id_business, 'debt_question', NEW.id::text, 'customer', NEW.id_customer) ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  ELSE
    INSERT INTO public.push_outbox (id_business, event, ref, audience)
    VALUES (NEW.id_business, 'debt_denied', NEW.id::text, 'staff') ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_debt_confirmation_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_confirmation_push() FROM PUBLIC;
CREATE TRIGGER trg_debt_confirmation_push_ask AFTER INSERT ON public.debt_confirmation
  FOR EACH ROW EXECUTE FUNCTION public.fn_debt_confirmation_push();
CREATE TRIGGER trg_debt_confirmation_push_denied AFTER UPDATE OF status ON public.debt_confirmation
  FOR EACH ROW WHEN (NEW.status = 'denied' AND OLD.status = 'pending')
  EXECUTE FUNCTION public.fn_debt_confirmation_push();

CREATE FUNCTION public.fn_queue_paid_time_reminders()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_count integer;
BEGIN
  INSERT INTO public.push_outbox (id_business, event, ref, audience)
  SELECT b.id, 'paid_time_ends', pg_catalog.to_char(b.subscribed_until AT TIME ZONE 'UTC', 'YYYY-MM-DD') || '/' || d.days, 'owner'
    FROM public.business b
    CROSS JOIN LATERAL (SELECT pg_catalog.ceil(EXTRACT(EPOCH FROM b.subscribed_until - pg_catalog.now()) / 86400)::integer AS days) d
   WHERE b.closed_at IS NULL AND b.subscribed_until > pg_catalog.now() AND d.days IN (7, 3, 1)
  ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END
$$;
ALTER FUNCTION public.fn_queue_paid_time_reminders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_queue_paid_time_reminders() FROM PUBLIC;

CREATE FUNCTION public.push_batch(p_limit integer)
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
      FROM (SELECT id_business, id FROM public.push_outbox
             WHERE sent_at IS NULL AND created_at > pg_catalog.now() - interval '1 day'
               AND (claimed_at IS NULL OR claimed_at < pg_catalog.now() - interval '2 minutes')
             ORDER BY created_at LIMIT p_limit FOR UPDATE SKIP LOCKED) w
     WHERE o.id_business = w.id_business AND o.id = w.id
    RETURNING o.*)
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
        WHEN 'debt_question' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation, 'amount', rt.amount, 'currency', cu.code, 'decimals', cu.decimal_places)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                  JOIN public.currency cu ON cu.id_business = rt.id_business AND cu.id = rt.id_currency
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        WHEN 'debt_denied' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        ELSE pg_catalog.jsonb_build_object('days', pg_catalog.split_part(t.ref, '/', 2)::integer)
      END),
      'devices', COALESCE(CASE WHEN t.audience = 'customer' THEN
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', cs.endpoint, 'p256dh', cs.p256dh, 'auth', cs.auth_secret, 'language', cs.language))
             FROM public.customer_push_subscription cs WHERE cs.id_customer = t.id_customer)
        ELSE
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', ss.endpoint, 'p256dh', ss.p256dh, 'auth', ss.auth_secret, 'language', ss.language))
             FROM public.staff_push_subscription ss JOIN public.staff st ON st.id_business = ss.id_business AND st.id = ss.id_staff
            WHERE ss.id_business = t.id_business AND st.is_active AND NOT st.is_deleted
              AND (st.is_admin OR (t.audience = 'staff' AND CASE t.event
                    WHEN 'debt_denied' THEN public.fn_has_permission(st.id_business, st.id, 'take_payment')
                      OR public.fn_has_permission(st.id_business, st.id, 'manage_customers') OR public.fn_has_permission(st.id_business, st.id, 'corrections')
                    ELSE public.fn_has_permission(st.id_business, st.id, 'online_orders') END)))
        END, '[]'::jsonb)) ORDER BY t.created_at), '[]'::jsonb)
    INTO v
    FROM taken t JOIN public.business b ON b.id = t.id_business;
  RETURN v;
END
$$;
ALTER FUNCTION public.push_batch(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_batch(integer) FROM PUBLIC;

CREATE FUNCTION public.push_done(p_id_business bigint, p_id bigint, p_gone text[])
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_marked boolean;
BEGIN
  IF p_id_business IS NULL OR p_id IS NULL OR COALESCE(pg_catalog.cardinality(p_gone), 0) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which notification, and at most 500 gone devices', NULL, NULL);
  END IF;
  UPDATE public.push_outbox SET sent_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id AND sent_at IS NULL AND claimed_at IS NOT NULL;
  v_marked := FOUND;
  IF COALESCE(pg_catalog.cardinality(p_gone), 0) > 0 THEN
    DELETE FROM public.staff_push_subscription WHERE endpoint = ANY (p_gone);
    DELETE FROM public.customer_push_subscription WHERE endpoint = ANY (p_gone);
  END IF;
  RETURN v_marked;
END
$$;
ALTER FUNCTION public.push_done(bigint, bigint, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_done(bigint, bigint, text[]) FROM PUBLIC;

CREATE PROCEDURE public.wake_push_sender()
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_url text; v_key text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.push_outbox WHERE sent_at IS NULL AND created_at > pg_catalog.now() - interval '1 day'
                   AND (claimed_at IS NULL OR claimed_at < pg_catalog.now() - interval '2 minutes')) THEN
    RETURN;
  END IF;
  IF pg_catalog.to_regproc('net.http_post') IS NULL OR pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_url USING 'push_sender_url';
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_key USING 'push_sender_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_url, '{}'::jsonb, pg_catalog.jsonb_build_object('Content-Type', 'application/json', 'x-push-key', v_key);
END
$$;
ALTER PROCEDURE public.wake_push_sender() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.wake_push_sender() FROM PUBLIC;

CREATE OR REPLACE PROCEDURE public.run_cloud_hourly_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; c record;
BEGIN
  -- OWNER EMAIL CHANGE RULE: a request not confirmed within its hour shows 'expired' (confirm_email_change already
  -- refuses it after expires_at; this keeps the status true)
  UPDATE public.business_email_change SET status = 'expired', updated_at = pg_catalog.now()
   WHERE status = 'pending' AND expires_at <= pg_catalog.now();
  COMMIT;
  -- PUSH RULE: the owner's reminders 7, 3 and 1 days before the paid time ends (SUBSCRIPTION RULE point 5), and the queue
  -- kept short: a notification sent, or never sendable, more than 7 days ago is history nobody reads
  PERFORM public.fn_queue_paid_time_reminders();
  DELETE FROM public.push_outbox WHERE COALESCE(sent_at, created_at) < pg_catalog.now() - interval '7 days';
  COMMIT;
  -- CUSTOMER ACCOUNT DELETION RULE step 2, cloud mode: each cloud-mode business erases its own delivery records of
  -- deleted customers, one business at a time, each erase in its own transaction
  FOR b IN SELECT id FROM public.business WHERE sync_type = 'cloud' AND closed_at IS NULL ORDER BY id LOOP
    FOR c IN SELECT DISTINCT t.id_customer FROM public.customer_order_tracking t JOIN public.customer cu ON cu.id = t.id_customer AND cu.is_deleted
              WHERE t.id_business = b.id AND t.status IN ('delivered', 'picked_up', 'cancelled')
                AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
                AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL)
     AND EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation AND r.is_discharged) LOOP   -- bill closed (0102)
      PERFORM public.erase_customer_delivery_data(b.id, c.id_customer);
      COMMIT;
    END LOOP;
  END LOOP;
END
$$;
ALTER PROCEDURE public.run_cloud_hourly_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_cloud_hourly_jobs() FROM PUBLIC;

-- every 10 seconds, where pg_cron is offered; a pg_cron without second schedules runs it every minute
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_available_extensions WHERE name = 'pg_cron') THEN
    CREATE EXTENSION IF NOT EXISTS pg_cron;
    BEGIN
      PERFORM cron.schedule('fasolya-wake-push-sender', '10 seconds', 'CALL public.wake_push_sender()');
    EXCEPTION WHEN others THEN
      PERFORM cron.schedule('fasolya-wake-push-sender', '* * * * *', 'CALL public.wake_push_sender()');
    END;
  END IF;
END $$;
