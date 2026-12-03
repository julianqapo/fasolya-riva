-- fn_reservation_order_pending_guard() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DATABASE IS THE GATE RULE for app orders. (1) Only a waiting order changes status: approved, rejected and
--           expired are final (ORDER_NOT_PENDING). Cancelled is final for everyone except the customer who cancelled:
--           that customer may set it back to pending (restore_cancelled_order), and nobody else may, including staff
--           (NO_PERMISSION). (2) A gift wish's gifter is set only while it waits, and once set it is never replaced by
--           another gifter, only cleared (WISH_TAKEN). The functions check first (approve_online_order_cloud,
--           cancel_pending_order, restore_cancelled_order, gift_wish, set_pending_order_status, switch_step).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_order_pending_guard BEFORE UPDATE ON reservation_order_pending FOR EACH ROW
-- TABLES:   none besides the row
-- LOCKS:    none (every writer updates by compare-and-set on status, or locks the row)
-- ERRORS:   ORDER_NOT_PENDING, NO_PERMISSION, WISH_TAKEN.

CREATE FUNCTION public.fn_reservation_order_pending_guard()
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
CREATE TRIGGER trg_reservation_order_pending_guard BEFORE UPDATE ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_pending_guard();
