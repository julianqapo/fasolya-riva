-- 0395_order_flood
--
-- RUNS ON: cloud
-- WHAT:    ORDER FLOOD RULE: one customer has at most 3 takeaway and delivery orders waiting at one business, and sends it at most
--          10 in 30 minutes; one more is refused with TOO_MANY_ORDERS. Held by the table (fn_reservation_order_pending_limit), so a
--          cancelled order sent again counts too; restore_cancelled_order now takes the business lock first, so it and a checkout at
--          the same moment count each other. Orders at a table and gift wishes never count.
-- WHY:     Owner, 2026-12-22, from the security review: a loop of takeaway orders filled the Online orders screen and rang every
--          staff phone. Sending and cancelling in a loop did the same, so the second limit counts what was sent, not what waits.
-- SAFE:    Triggers only, no new rule on saved rows: orders waiting now stay, and are answered, cancelled and expire as before.
--          checkout_order and restore_cancelled_order keep their inputs and outputs. The table is cloud only.
-- MATCHES: sql/triggers/fn_reservation_order_pending_limit.sql, sql/tables/reservation_order_pending.sql,
--          sql/rpc/restore_cancelled_order.sql, sql/rpc/checkout_order.sql (its header)
-- TESTS:   sql_test/attack/128_order_flood.sql

-- sql/triggers/fn_reservation_order_pending_limit.sql
CREATE FUNCTION public.fn_reservation_order_pending_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r record; v_waiting bigint; v_sent bigint;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- any other change of a waiting order (answered, expired, a phone erased) sends nothing
    IF NOT EXISTS (SELECT 1 FROM old_rows o JOIN new_rows n ON n.id_business = o.id_business AND n.id = o.id
                    WHERE o.status = 'cancelled' AND n.status = 'pending') THEN
      RETURN NULL;
    END IF;
  END IF;
  FOR r IN SELECT DISTINCT n.id_business, n.id_customer FROM new_rows n
            WHERE n.status = 'pending' AND NOT n.is_gift_wish AND n.order_type <> 'on_site' LOOP
    SELECT COUNT(DISTINCT p.order_group) FILTER (WHERE p.status = 'pending'),
           COUNT(DISTINCT p.order_group) FILTER (WHERE p.created_at > pg_catalog.now() - interval '30 minutes')
      INTO v_waiting, v_sent
      FROM public.reservation_order_pending p
     WHERE p.id_business = r.id_business AND p.id_customer = r.id_customer AND NOT p.is_gift_wish AND p.order_type <> 'on_site';
    IF v_waiting > 3 OR v_sent > 10 THEN
      PERFORM public.fn_raise('TOO_MANY_ORDERS', 'too many orders from this customer here: wait for an answer, or half an hour',
        'reservation_order_pending', NULL);
    END IF;
  END LOOP;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_limit() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_limit() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_limit AFTER INSERT ON public.reservation_order_pending
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION public.fn_reservation_order_pending_limit();
CREATE TRIGGER trg_reservation_order_pending_limit_again AFTER UPDATE ON public.reservation_order_pending
  REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION public.fn_reservation_order_pending_limit();

-- sql/rpc/restore_cancelled_order.sql
CREATE OR REPLACE FUNCTION public.restore_cancelled_order(p_id_business bigint, p_order_group uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_n bigint;
BEGIN
  v_me := public.fn_customer_login();
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);   -- the business lock, as every new order takes it (ORDER FLOOD RULE, 0395)

  PERFORM 1 FROM public.reservation_order_pending
   WHERE id_business = p_id_business AND order_group = p_order_group AND id_customer = v_me
   FOR UPDATE;

  UPDATE public.reservation_order_pending
     SET status = 'pending', id_staff_approved = NULL, approved_at = NULL, rejected_reason = NULL, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND order_group = p_order_group AND id_customer = v_me AND status = 'cancelled'
     AND id_customer_gifter IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'This order can no longer be sent again', 'reservation_order_pending', NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('restored', v_n);
END
$$;
