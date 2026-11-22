-- fn_reservation_order_lock_fields() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A saved line's bill, product, quantity, prices and batch never change: totals and stock were
--           made when it was added. Only price_buy may change, inside correct_batch.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_order_lock_fields BEFORE UPDATE ON reservation_order FOR EACH ROW WHEN a fixed field changes
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   LINE_LOCKED.

CREATE FUNCTION public.fn_reservation_order_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.id_reservation IS DISTINCT FROM OLD.id_reservation OR NEW.id_product IS DISTINCT FROM OLD.id_product
     OR NEW.quantity IS DISTINCT FROM OLD.quantity OR NEW.price_sell IS DISTINCT FROM OLD.price_sell
     OR NEW.id_product_finish IS DISTINCT FROM OLD.id_product_finish OR NEW.id_product_prep IS DISTINCT FROM OLD.id_product_prep
     OR NEW.parent_order_id IS DISTINCT FROM OLD.parent_order_id
     OR COALESCE(pg_catalog.current_setting('app.correct_batch', true), '') <> 'on' THEN
    PERFORM public.fn_raise('LINE_LOCKED',
      pg_catalog.format('order line %s.%s: bill, product, quantity, prices and batch cannot change', NEW.id_business, NEW.id),
      'reservation_order', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_lock_fields BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.id_reservation IS DISTINCT FROM NEW.id_reservation OR OLD.id_product IS DISTINCT FROM NEW.id_product
                     OR OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.price_sell IS DISTINCT FROM NEW.price_sell
                     OR OLD.price_buy IS DISTINCT FROM NEW.price_buy OR OLD.id_product_finish IS DISTINCT FROM NEW.id_product_finish
                     OR OLD.id_product_prep IS DISTINCT FROM NEW.id_product_prep OR OLD.parent_order_id IS DISTINCT FROM NEW.parent_order_id)
 ) EXECUTE FUNCTION public.fn_reservation_order_lock_fields();
