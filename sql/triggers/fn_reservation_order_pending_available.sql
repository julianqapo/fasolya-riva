-- fn_reservation_order_pending_available() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DATABASE IS THE GATE RULE for new app orders (0085): a waiting order (checkout_order) or a gift wish
--           (create_gift_wish) is saved only for a business that is not closed (BUSINESS_CLOSED), and only for a product
--           that is sold now: active, not removed, and in a menu section that is not removed (PRODUCT_UNAVAILABLE). The
--           same thing the menu shows (get_menu), so a customer can never order what the menu hides. The functions check
--           first for a clear message; this holds it for any future function or direct write.
--           Example: Riva removes the "Breakfast" section at 12:00; a phone that still had the old menu open orders a
--           breakfast plate at 12:05 and the kitchen gets an order for a dish Riva no longer serves.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_order_pending_available BEFORE INSERT ON reservation_order_pending FOR EACH ROW
-- TABLES:   business, product, menu, product_price, product_prep (read, fn_sale_reasons), filtered by the row's own id_business
-- LOCKS:    none of its own: every writer of business, product and menu holds the business lock, and so does every
--           inserter of this table (fn_block_on_lockdown), so they cannot change between this check and the insert
-- ERRORS:   BUSINESS_CLOSED, PRODUCT_UNAVAILABLE, COST_MISSING (0306: a dish made here with no kitchen cost)

CREATE FUNCTION public.fn_reservation_order_pending_available()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = NEW.id_business AND closed_at IS NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', NEW.id_business), 'business', NEW.id_business);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu
                  WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_active AND NOT p.is_deleted AND NOT m.is_deleted) THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold now', NEW.id_product), 'product', NEW.id_product);
  END IF;
  -- a dish made here with no kitchen cost: get_menu hides it, and approval would refuse it (0306; owner, 2026-12-13)
  IF 'no_cost' = ANY(public.fn_sale_reasons(NEW.id_business, NEW.id_product)) THEN
    PERFORM public.fn_raise('COST_MISSING', pg_catalog.format('prepared product %s has no cost', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_available() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_available() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_available BEFORE INSERT ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_pending_available();
