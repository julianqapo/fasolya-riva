-- 0245_order_sent_again_waits_afresh
--
-- RUNS ON: cloud
-- WHAT:    An app order the customer sends again (cancelled → pending, restore_cancelled_order) counts as sent now: the
--          table's guard sets its created_at to this moment, whatever the writer gave, so it waits a fresh 30 minutes
--          before expire_waiting_orders ends it (ORDER SENT AGAIN RULE, WAITING ORDER TIMEOUT RULE).
-- WHY:     The expiry counts from created_at, and sending again kept the first time. An order sent again more than 30
--          minutes after it was first sent expired within a minute, before any waiter saw it; the staff app also hid it
--          at once, since it counts its 30 minutes from the same time.
--          Example: Sara orders a pizza at 20:00 and the shop's internet drops after the waiter accepts it; at 20:25 she
--          cancels, staff call her once the internet is back, and she sends it again at 20:35. At 20:36 it was expired
--          and her phone said "The place didn't answer".
-- SAFE:    A replacement of the guard's function, nothing else. No table change, nothing to repair: an order already
--          expired stays expired (a final status). Every other check of the guard is unchanged.
-- MATCHES: sql/triggers/fn_reservation_order_pending_guard.sql, sql/rpc/restore_cancelled_order.sql (its header)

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
    NEW.created_at := pg_catalog.now();   -- sent again now: a fresh 30 minutes before it expires (0245)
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
