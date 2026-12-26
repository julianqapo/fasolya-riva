-- push_batch(p_limit integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   PUSH RULE point 5: the push sender takes up to p_limit waiting notifications (1–100, oldest first; it asks for 5 at a time) and gets,
--            for each, what its text needs and every device to send it to. Taking a row marks it claimed in the same
--            statement (FOR UPDATE SKIP LOCKED), so two sender runs never take the same row; a row whose run died is
--            taken again after 2 minutes. A row older than a day is not sent any more (the moment has passed).
--            A row some of whose devices already have it (push_outbox.sent_to, written by push_later, 0402) comes with the
--            other devices only, so a device is never sent the same notification twice.
--            A notification never tried is taken before one waiting for another try, each group oldest first (0403).
--            Why: a row with a device to try later comes again every 2 minutes for a day, and a device that does not
--            answer costs the sender 10 seconds; taken oldest first, those rows went ahead of every new notification of
--            every business. Example: Firefox's push service is down for an hour; Riva's 30 waiting orders were tried
--            again every 2 minutes, and Adam Grill's new order rang minutes late.
--            again says whether the row was taken before (0404). Why: a device that gave no answer may have the notification
--            already, so the sender sends it once more only. Example: Sara's phone got "Your order is ready", its push
--            service answered after 12 seconds, and the same one was sent to her every 2 minutes for a day.
--            The LIMIT p_limit FOR UPDATE SKIP LOCKED selection runs inside WITH w AS MATERIALIZED (0413). Why: without
--            MATERIALIZED, PostgreSQL can plan UPDATE ... FROM (subquery) as a Nested Loop and re-run the inner LIMIT
--            subquery for each scanned row of push_outbox, claiming more than p_limit notifications in one call.
--            Who gets it:
--              customer  that customer's devices (customer_push_subscription);
--              owner     the owner's devices;
--              staff     the owner's and active staff's devices, of those who handle the event: online_orders for a new
--                        online order and an order done; take_payment, manage_customers or corrections for a denied debt
--                        (DEBT CONFIRMATION RULE point 5).
-- INPUTS:    p_limit
-- OUTPUT:    [{id_business, id, event, audience, again, data, devices: [{endpoint, p256dh, auth, language}]}]; data holds only what
--            the text says: the business's name, the bill, the order type, a cancel reason, a debt's amount and currency,
--            the days left.
--            In the order the sender works them: never tried first, then the ones tried before, each oldest first (0403).
-- TABLES:    push_outbox (update claimed_at), business, staff, staff_push_subscription, customer_push_subscription,
--            reservation_order_pending, order_status, customer_order_tracking, debt_confirmation, reservation_transaction,
--            debt_request (0235), currency (read)
-- LOCKS:     the rows it takes FOR UPDATE SKIP LOCKED
-- CHECKS:    p_limit between 1 and 100 (INVALID_VALUE)
-- CALLED BY: the push sender (cloud/functions/push-sender), through the cloud's own database connection
-- ACCESS:    never granted to any login. SECURITY DEFINER, owner fasolya_api, SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.push_batch(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a batch holds 1 to 100', NULL, NULL); END IF;
  WITH w AS MATERIALIZED (
    SELECT id_business, id, (claimed_at IS NOT NULL) AS again FROM public.push_outbox
     WHERE sent_at IS NULL AND created_at > pg_catalog.now() - interval '1 day'
       AND (claimed_at IS NULL OR claimed_at < pg_catalog.now() - interval '2 minutes')
     ORDER BY (claimed_at IS NOT NULL), created_at LIMIT p_limit FOR UPDATE SKIP LOCKED
  ), taken AS (
    UPDATE public.push_outbox o SET claimed_at = pg_catalog.now()
      FROM w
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
