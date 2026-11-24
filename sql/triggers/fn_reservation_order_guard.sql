-- fn_reservation_order_guard() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE for order lines. (1) A closed bill takes no new line, except the kept part of a line
--           returned in the same action (return_items: a line of this bill, same product and price, cancelled in this
--           transaction), and a line marked ready is never set back to not ready (BILL_CLOSED). (2) A new line on an
--           open bill needs a product that is active and not removed (PRODUCT_UNAVAILABLE). The functions check the
--           same first (fn_place_order_line, set_line_done) for their friendly answers; this holds for every writer.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_order_guard BEFORE INSERT OR UPDATE OF is_done ON reservation_order FOR EACH ROW (skips
--           sync pushes: the local server's own copy of this trigger already checked them)
-- TABLES:   reservation, reservation_order, product (read)
-- LOCKS:    none of its own: every writer of a line locks the bill first (fn_place_order_line, set_line_done, return_items)
-- ERRORS:   BILL_CLOSED, PRODUCT_UNAVAILABLE.

CREATE FUNCTION public.fn_reservation_order_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closed boolean;
BEGIN
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  IF TG_OP = 'UPDATE' THEN
    IF v_closed AND OLD.is_done AND NOT NEW.is_done THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed: its lines stay ready', NEW.id_reservation), 'reservation_order', NEW.id);
    END IF;
    RETURN NEW;
  END IF;
  -- the kept part of a line returned in this same action (return_items), on an open or a closed bill
  IF EXISTS (SELECT 1 FROM public.reservation_order o WHERE o.id_business = NEW.id_business AND o.id_reservation = NEW.id_reservation
               AND o.is_deleted AND o.deleted_at = pg_catalog.now() AND o.id_product = NEW.id_product AND o.price_sell = NEW.price_sell) THEN
    RETURN NEW;
  END IF;
  IF v_closed THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed', NEW.id_reservation), 'reservation_order', NULL);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_active AND NOT p.is_deleted) THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold right now', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_guard() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_guard BEFORE INSERT OR UPDATE OF is_done ON public.reservation_order
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_reservation_order_guard();
