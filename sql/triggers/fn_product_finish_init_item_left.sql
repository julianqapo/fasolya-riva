-- fn_product_finish_init_item_left() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A new batch starts with all its units left; when correct_batch changes the quantity, what is
--           left becomes the new quantity minus what already left the batch. Refuses a batch on a
--           product made in the kitchen, which has no stock.
-- KIND:     GUARD and COMPUTE
-- ATTACHED: trg_product_finish_init_item_left_insert BEFORE INSERT, and
--           trg_product_finish_init_item_left_update BEFORE UPDATE OF quantity (only correct_batch),
--           ON product_finish FOR EACH ROW (two triggers, TRIGGER CONDITION RULE)
-- TABLES:   product (read), product_finish_movement (read)
-- LOCKS:    none of its own: correct_batch locks the batch before the update
-- ERRORS:   PRODUCT_IS_PREPARED.

CREATE FUNCTION public.fn_product_finish_init_item_left()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF (SELECT is_prepared FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id_product) THEN
      PERFORM public.fn_raise('PRODUCT_IS_PREPARED',
        pg_catalog.format('product %s is made in the kitchen and has no stock', NEW.id_product), 'product', NEW.id_product);
    END IF;
    NEW.item_left := NEW.quantity;
  ELSE
    NEW.item_left := NEW.quantity - COALESCE((SELECT SUM(m.quantity) FROM public.product_finish_movement m
                                               WHERE m.id_business = NEW.id_business AND m.id_product_finish = NEW.id), 0);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_init_item_left() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_init_item_left() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_init_item_left_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_finish_init_item_left();
CREATE TRIGGER trg_product_finish_init_item_left_update BEFORE UPDATE OF quantity ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.quantity IS DISTINCT FROM NEW.quantity)) EXECUTE FUNCTION public.fn_product_finish_init_item_left();
