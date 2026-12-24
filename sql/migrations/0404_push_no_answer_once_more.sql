-- 0404_push_no_answer_once_more
--
-- RUNS ON: cloud
-- WHAT:    push_batch says for each notification whether it was taken before (again), so the push sender sends it once more
--          only to a device that gave no answer, instead of every 2 minutes for a day (PUSH RULE point 5).
-- WHY:     Review, 2026-12-23 (owner's OK): an answer that takes over 10 seconds counts as none, though the phone may have the
--          notification. Example: Sara's tablet and phone both get "Your order is ready"; the phone's push service answers
--          after 12 seconds, so push_outbox.sent_to holds the tablet only, and her phone rang for the same order again and
--          again. A device whose push service says "busy" is still tried every 2 minutes: that one surely has nothing.
-- SAFE:    One more key in the answer; no input changes. The sender uploaded before this migration does not read it.
-- MATCHES: sql/rpc/push_batch.sql
-- TESTS:   sql_test/attack/36_push_outbox.sql (N33), cloud/functions/push-sender/message.test.ts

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
      'id_business', t.id_business, 'id', t.id, 'event', t.event, 'audience', t.audience, 'again', t.again,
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
