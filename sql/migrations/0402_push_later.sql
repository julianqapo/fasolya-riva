-- 0402_push_later
--
-- RUNS ON: cloud
-- WHAT:    A notification some of whose devices must be tried later is tried again for those devices (PUSH RULE point 5):
--          - push_outbox.sent_to: the devices' addresses that already have the notification (or were refused or are gone)
--            while another device of the same row still waits; at most 1000, none empty (push_outbox_sent_to_check, NOT VALID);
--          - push_later: the push sender notes those devices on a row it claimed and leaves the row unsent, so push_batch
--            takes it again 2 minutes later; it forgets the devices the push service says are gone, as push_done does;
--          - push_batch: a row comes with only the devices not in sent_to.
-- WHY:     Review, 2026-12-23: a row was left for another try only when every device answered "try later"; with one device
--          sent, push_done marked the whole row sent. Example: Sara has the app on her phone and her tablet; "Your order is
--          ready" reaches the tablet at home, the push service is busy for the phone in her pocket, and the phone never rang.
-- SAFE:    The column is new, with a default, so every row saved before is "nobody has it yet", which is what it was; the
--          table is cloud only, so no shop's sync is touched. push_batch and push_done keep their inputs and outputs; the
--          sender uploaded before this migration never calls push_later and works as before.
-- MATCHES: sql/tables/push_outbox.sql, sql/rpc/push_later.sql, sql/rpc/push_batch.sql
-- TESTS:   sql_test/attack/36_push_outbox.sql

-- sql/tables/push_outbox.sql
ALTER TABLE public.push_outbox ADD COLUMN sent_to text[] NOT NULL DEFAULT '{}';
ALTER TABLE public.push_outbox ADD CONSTRAINT push_outbox_sent_to_check
  CHECK (pg_catalog.cardinality(sent_to) <= 1000 AND pg_catalog.array_position(sent_to, NULL) IS NULL) NOT VALID;

-- sql/rpc/push_later.sql
CREATE FUNCTION public.push_later(p_id_business bigint, p_id bigint, p_handled text[], p_gone text[])
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_noted boolean;
BEGIN
  IF p_id_business IS NULL OR p_id IS NULL OR COALESCE(pg_catalog.cardinality(p_handled), 0) NOT BETWEEN 1 AND 500
     OR pg_catalog.array_position(p_handled, NULL) IS NOT NULL OR COALESCE(pg_catalog.cardinality(p_gone), 0) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which notification, 1 to 500 devices that have it, and at most 500 gone devices', NULL, NULL);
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
        END, '[]'::jsonb)) ORDER BY t.created_at), '[]'::jsonb)
    INTO v
    FROM taken t JOIN public.business b ON b.id = t.id_business;
  RETURN v;
END
$$;
ALTER FUNCTION public.push_batch(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_batch(integer) FROM PUBLIC;
