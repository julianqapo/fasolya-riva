-- fn_product_lock_fields() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A product's unit and prepared / finished flag never change once it has a batch, a prep cost or
--           a sale: every quantity is in its unit, and the flag decides whether a sale takes stock.
-- KIND:     GUARD
-- ATTACHED: trg_product_lock_fields BEFORE UPDATE ON product FOR EACH ROW WHEN unit or is_prepared change
-- TABLES:   product (lock), product_finish, product_prep, reservation_order (read)
-- LOCKS:    this product row FOR UPDATE
-- ERRORS:   PRODUCT_LOCKED.

CREATE FUNCTION public.fn_product_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.product_finish WHERE id_business = NEW.id_business AND id_product = NEW.id)
  OR EXISTS (SELECT 1 FROM public.product_prep WHERE id_business = NEW.id_business AND id_product = NEW.id)
  OR EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = NEW.id_business AND id_product = NEW.id) THEN
    PERFORM public.fn_raise('PRODUCT_LOCKED',
      pg_catalog.format('product %s.%s: unit and prepared/finished cannot change once it has stock, a cost or a sale', NEW.id_business, NEW.id),
      'product', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_product_lock_fields BEFORE UPDATE ON public.product
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.unit IS DISTINCT FROM NEW.unit OR OLD.is_prepared IS DISTINCT FROM NEW.is_prepared)
 ) EXECUTE FUNCTION public.fn_product_lock_fields();
