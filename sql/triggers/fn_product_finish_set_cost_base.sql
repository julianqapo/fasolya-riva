-- fn_product_finish_set_cost_base() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A batch's cost per unit in the base currency: a purchase at its invoice's saved rate, a
--           production batch as typed (already base). Recomputed with the same saved rate when
--           correct_batch changes the cost.
-- KIND:     COMPUTE
-- ATTACHED: trg_product_finish_set_cost_base_insert BEFORE INSERT, and
--           trg_product_finish_set_cost_base_update BEFORE UPDATE OF cost, ON product_finish FOR EACH ROW
-- TABLES:   business (lock), invoice, currency (read)
-- LOCKS:    the business row FOR KEY SHARE (BASE CURRENCY LOCK)
-- ERRORS:   NOT_FOUND.

CREATE FUNCTION public.fn_product_finish_set_cost_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rate numeric; v_inv_dec integer; v_base_dec integer;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  IF NEW.source = 'purchase' THEN
    SELECT i.exchange_rate, ci.decimal_places, cb.decimal_places INTO v_rate, v_inv_dec, v_base_dec
      FROM public.invoice i
      JOIN public.currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
      JOIN public.currency cb ON cb.id_business = i.id_business AND cb.is_base
     WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
    END IF;
    NEW.cost_base := public.fn_to_base(NEW.cost, v_rate, v_inv_dec, v_base_dec);
  ELSE
    NEW.cost_base := NEW.cost;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_set_cost_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_set_cost_base() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_set_cost_base_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_finish_set_cost_base();
CREATE TRIGGER trg_product_finish_set_cost_base_update BEFORE UPDATE OF cost ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.cost IS DISTINCT FROM NEW.cost)) EXECUTE FUNCTION public.fn_product_finish_set_cost_base();
