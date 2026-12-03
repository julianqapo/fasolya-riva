-- 0206_customer_restores_cancelled_order
--
-- RUNS ON: cloud
-- WHAT:    restore_cancelled_order, and the app-order guard allows cancelled → pending only for the customer who cancelled.
-- WHY:     In hybrid the shop PC can put a dish on a bill before the cloud is told. The customer still sees waiting and
--          cancels. That cancel stands. Staff cannot change it. The customer sends the order back to waiting if they
--          still want it, and staff accept it again. A direct write that sets cancelled to approved, or to pending
--          as anyone but that customer, is refused.
--          Example: Sara cancels her burger because the phone still said waiting. The waiter cannot mark it approved.
--          She taps "I still want it", the row is pending again, and the waiter accepts it onto the bill.
-- SAFE:    A new function and a replacement of the guard. No table change, nothing to repair. The guard still refuses
--          every other change of a final status.
-- MATCHES: sql/rpc/restore_cancelled_order.sql, sql/triggers/fn_reservation_order_pending_guard.sql

CREATE OR REPLACE FUNCTION public.fn_reservation_order_pending_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- cancelled → pending is the customer's own "I still want it". Staff, the shop PC and a direct write cannot do it.
  IF OLD.status = 'cancelled' AND NEW.status = 'pending'
     AND NEW.id_customer IS NOT DISTINCT FROM OLD.id_customer
     AND OLD.id_customer_gifter IS NULL AND NEW.id_customer_gifter IS NULL THEN
    IF public.fn_customer_login() IS DISTINCT FROM OLD.id_customer THEN
      PERFORM public.fn_raise('NO_PERMISSION', pg_catalog.format('only the customer who cancelled app order %s can send it again', NEW.id), 'reservation_order_pending', NEW.id);
    END IF;
  ELSIF OLD.status <> 'pending' AND NEW.status IS DISTINCT FROM OLD.status THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', pg_catalog.format('app order %s is %s and cannot change', NEW.id, OLD.status), 'reservation_order_pending', NEW.id);
  END IF;
  IF NEW.id_customer_gifter IS NOT NULL AND NEW.id_customer_gifter IS DISTINCT FROM OLD.id_customer_gifter
     AND (OLD.id_customer_gifter IS NOT NULL OR OLD.status <> 'pending') THEN
    PERFORM public.fn_raise('WISH_TAKEN', pg_catalog.format('wish %s was already gifted or is no longer open', NEW.id), 'reservation_order_pending', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_guard() FROM PUBLIC;

-- sql/rpc/restore_cancelled_order.sql
CREATE FUNCTION public.restore_cancelled_order(p_id_business bigint, p_order_group uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_n bigint;
BEGIN
  v_me := public.fn_customer_login();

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
ALTER FUNCTION public.restore_cancelled_order(bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.restore_cancelled_order(bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.restore_cancelled_order(bigint, uuid) TO authenticated;
