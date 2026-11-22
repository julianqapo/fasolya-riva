-- fn_product_finish_apply_movement() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Keeps a batch's item_left = quantity − its movements after every movement, and refuses one
--           that would leave the batch below zero, whichever function made it.
-- KIND:     GUARD and COMPUTE
-- ATTACHED: trg_product_finish_movement_apply AFTER INSERT ON product_finish_movement FOR EACH ROW
--           (movements are append-only, so INSERT is the only event)
-- TABLES:   product_finish (lock, update), product_finish_movement (read)
-- LOCKS:    the batch row FOR UPDATE
-- ERRORS:   INSUFFICIENT_STOCK.

CREATE FUNCTION public.fn_product_finish_apply_movement()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_qty numeric; v_left numeric;
BEGIN
  SELECT quantity INTO v_qty FROM public.product_finish
   WHERE id_business = NEW.id_business AND id = NEW.id_product_finish FOR UPDATE;
  v_left := v_qty - COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                               WHERE id_business = NEW.id_business AND id_product_finish = NEW.id_product_finish), 0);
  IF v_left < 0 THEN
    PERFORM public.fn_raise('INSUFFICIENT_STOCK',
      pg_catalog.format('batch %s.%s would go negative: only %s left', NEW.id_business, NEW.id_product_finish, v_left + NEW.quantity),
      'product_finish', NEW.id_product_finish);
  END IF;
  UPDATE public.product_finish SET item_left = v_left WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_product_finish_apply_movement() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_apply_movement() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_movement_apply AFTER INSERT ON public.product_finish_movement
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_finish_apply_movement();
