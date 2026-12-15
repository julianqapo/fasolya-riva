-- fn_product_removed_has_no_stock() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  REMOVED PRODUCT RULE (0346), first half: a product is removed only once nothing of it is left in stock. Refused
--           with PRODUCT_HAS_STOCK while product.item_left, or any of its batches, is above 0: staff sell it, write it off, use
--           it or send it back first. Held by the table (DATABASE IS THE GATE RULE), the one place it is checked: update_product
--           answers with its code. Why: a removed product leaves Inventory, so its batches could no longer be written off or
--           sent back and their value vanished, while the supplier's invoice still counted them. Example: the owner removes
--           Cola with 10 cans left (product_finish.item_left 10); nobody can reach the 10 cans any more.
--           A product sold from stock is not removed either while it is on an open bill (PRODUCT_ON_OPEN_BILL, 0352): taking it
--           off the bill would put stock back on a removed product, which PRODUCT_REMOVED refuses, so it could never come off.
--           Example: the last cola is on table 4, Cola is removed, and the waiter cannot cancel it. A dish made in the kitchen
--           has no stock, so its line is always cancelled and it is not held back.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_product_removed_has_no_stock BEFORE UPDATE ON product FOR EACH ROW, skips sync pushes,
--           WHEN (NOT OLD.is_deleted AND NEW.is_deleted)
-- TABLES:   product_finish, reservation, reservation_order (read)
-- LOCKS:    the product row (held by the UPDATE that fires it): a delivery, a sale or a return saving at the same second holds
--           it first, so it is waited for and its stock counted (LOCK BEFORE READ)
-- ERRORS:   PRODUCT_HAS_STOCK, PRODUCT_ON_OPEN_BILL
CREATE FUNCTION public.fn_product_removed_has_no_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.item_left > 0 OR EXISTS (SELECT 1 FROM public.product_finish WHERE id_business = NEW.id_business AND id_product = NEW.id AND item_left > 0) THEN
    PERFORM public.fn_raise('PRODUCT_HAS_STOCK', pg_catalog.format('product %s still has %s in stock; take it out first', NEW.id, NEW.item_left),
      'product', NEW.id);
  END IF;
  IF NOT NEW.is_prepared AND EXISTS (SELECT 1 FROM public.reservation_order ro
       JOIN public.reservation r ON r.id_business = ro.id_business AND r.id = ro.id_reservation AND NOT r.is_discharged
      WHERE ro.id_business = NEW.id_business AND ro.id_product = NEW.id AND NOT ro.is_deleted) THEN
    PERFORM public.fn_raise('PRODUCT_ON_OPEN_BILL', pg_catalog.format('product %s is on an open bill; close it or take the item off first', NEW.id),
      'product', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_removed_has_no_stock() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_removed_has_no_stock() FROM PUBLIC;

CREATE TRIGGER trg_product_removed_has_no_stock BEFORE UPDATE ON public.product
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NOT OLD.is_deleted AND NEW.is_deleted)
  EXECUTE FUNCTION public.fn_product_removed_has_no_stock();
