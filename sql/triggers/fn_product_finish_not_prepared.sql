-- fn_product_finish_not_prepared() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE: a dish cooked to order (product.is_prepared) never has stock, so no batch is saved
--           for it (PRODUCT_IS_PREPARED). receive_stock checks first.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_product_finish_not_prepared BEFORE INSERT ON product_finish FOR EACH ROW (skips sync pushes)
-- TABLES:   product (read)
-- LOCKS:    none (is_prepared is locked once the product is used, trg_product_lock_fields)
-- ERRORS:   PRODUCT_IS_PREPARED.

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
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_not_prepared() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_not_prepared() FROM PUBLIC;
CREATE TRIGGER trg_product_finish_not_prepared BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_product_finish_not_prepared();
