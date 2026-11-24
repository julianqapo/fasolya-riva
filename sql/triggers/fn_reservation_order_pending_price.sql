-- fn_reservation_order_pending_price() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  SHOWN PRICE RULE: keeps on every app order line the price its payer was shown, so approval can refuse a line
--           whose price changed meanwhile. On INSERT (checkout_order, create_gift_wish) and when a wish gets its gifter
--           (gift_wish: the gifter pays, at the price they see then) it sets price_shown to the product's current
--           product_price.price, overwriting anything sent; on every other UPDATE it keeps the old value. A trigger, so
--           no function and no direct write can save a price of its own (DATABASE IS THE GATE RULE).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE (and GUARD: PRICE_MISSING)
-- ATTACHED: trg_reservation_order_pending_price BEFORE INSERT OR UPDATE ON reservation_order_pending FOR EACH ROW
-- TABLES:   product_price (read), filtered by the row's own id_business
-- LOCKS:    the product's price row FOR SHARE (LOCK BEFORE READ: a price change at the same second waits for this order,
--           so the price saved is the one the customer was shown)
-- ERRORS:   PRICE_MISSING (the product has no price: it cannot be ordered)

CREATE FUNCTION public.fn_reservation_order_pending_price()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' OR (NEW.id_customer_gifter IS NOT NULL AND OLD.id_customer_gifter IS NULL) THEN
    SELECT price INTO NEW.price_shown FROM public.product_price
     WHERE id_business = NEW.id_business AND id_product = NEW.id_product FOR SHARE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('PRICE_MISSING', pg_catalog.format('product %s has no price', NEW.id_product), 'product', NEW.id_product);
    END IF;
  ELSE
    NEW.price_shown := OLD.price_shown;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_price() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_price() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_price BEFORE INSERT OR UPDATE ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_pending_price();
