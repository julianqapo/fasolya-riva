-- fn_product_finish_not_prepared() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE: what the shop makes never has stock. A dish cooked to order (product.is_prepared)
--           gets no batch (PRODUCT_IS_PREPARED), and a new batch is always bought on a supplier's invoice, never 'production'
--           (BATCH_NEEDS_INVOICE: STOCK FROM AN INVOICE RULE, owner 2026-12-19, 0371). receive_stock checks first.
--           Why: everything the shop makes is a prepared product with no stock, so a batch "made here" could only add stock
--           to a bought product. Example: Inventory's Made batch put 10 kg "made here" on Basmati rice, which is only bought.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_product_finish_not_prepared BEFORE INSERT ON product_finish FOR EACH ROW (skips sync pushes)
-- TABLES:   product (read)
-- LOCKS:    none (is_prepared is locked once the product is used, trg_product_lock_fields)
-- ERRORS:   PRODUCT_IS_PREPARED, BATCH_NEEDS_INVOICE.

CREATE FUNCTION public.fn_product_finish_not_prepared()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.product p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_prepared) THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', pg_catalog.format('product %s is cooked to order and has no stock', NEW.id_product), 'product', NEW.id_product);
  END IF;
  -- STOCK FROM AN INVOICE RULE (0371): batches already saved as 'production' stay; no new one is made
  IF NEW.source IS DISTINCT FROM 'purchase' THEN
    PERFORM public.fn_raise('BATCH_NEEDS_INVOICE', pg_catalog.format('stock for product %s comes in only on a supplier''s invoice', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_not_prepared() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_not_prepared() FROM PUBLIC;
CREATE TRIGGER trg_product_finish_not_prepared BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_product_finish_not_prepared();
