-- 0352_product_on_open_bill_stays
--
-- RUNS ON: both
-- WHAT:    REMOVED PRODUCT RULE: a product sold from stock is not removed while it is on an open bill (PRODUCT_ON_OPEN_BILL).
-- WHY:     since 0346 nothing puts stock back on a removed product, so its line on an open bill could never be cancelled.
--          Example: the last cola is on table 4, Cola is removed at 0 left, and the waiter cannot take it off the bill.
-- SAFE:    no table, column or input changes; no row is touched. Skips sync pushes. An app one version back shows its general
--          message for the new code.
-- MATCHES: sql/triggers/fn_product_removed_has_no_stock.sql; sql/tables/product.sql; sql/RULES.md REMOVED PRODUCT RULE
-- TESTS:   sql_test/attack/107_removed_product.sql (RP04, RP12)

-- triggers/fn_product_removed_has_no_stock.sql
CREATE OR REPLACE FUNCTION public.fn_product_removed_has_no_stock()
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
