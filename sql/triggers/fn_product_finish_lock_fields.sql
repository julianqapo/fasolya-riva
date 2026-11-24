-- fn_product_finish_lock_fields() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A saved batch's product, source and invoice never change; its quantity and total (and the costs
--           derived from them, BATCH TOTAL RULE) change only inside correct_batch (app.correct_batch = 'on' for that transaction), whose triggers
--           recompute what is left, the cost in base and the invoice. An edit would leave them wrong.
-- KIND:     GUARD
-- ATTACHED: trg_product_finish_lock_fields BEFORE UPDATE ON product_finish FOR EACH ROW WHEN a fixed field changes
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   BATCH_LOCKED.

CREATE FUNCTION public.fn_product_finish_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.id_product IS DISTINCT FROM OLD.id_product OR NEW.source IS DISTINCT FROM OLD.source
     OR NEW.id_invoice IS DISTINCT FROM OLD.id_invoice
     OR COALESCE(pg_catalog.current_setting('app.correct_batch', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BATCH_LOCKED',
      pg_catalog.format('batch %s.%s: product, source and invoice cannot change; quantity and total only through correct_batch', NEW.id_business, NEW.id),
      'product_finish', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_lock_fields BEFORE UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.id_product IS DISTINCT FROM NEW.id_product OR OLD.source IS DISTINCT FROM NEW.source
                     OR OLD.id_invoice IS DISTINCT FROM NEW.id_invoice OR OLD.quantity IS DISTINCT FROM NEW.quantity
                     OR OLD.cost IS DISTINCT FROM NEW.cost OR OLD.cost_base IS DISTINCT FROM NEW.cost_base
                     OR OLD.total_cost IS DISTINCT FROM NEW.total_cost)
 ) EXECUTE FUNCTION public.fn_product_finish_lock_fields();
