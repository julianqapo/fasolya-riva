-- fn_product_finish_movement_reverse() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A reversal movement gets its batch, type and quantity (× −1) from the original, never from the
--           app. A reversal of a reversal is refused, and a movement that belongs to an order line
--           (a sale, a wasted cancel) can only be reversed by cancelling that line, never on its own.
-- KIND:     GUARD and COMPUTE
-- ATTACHED: trg_product_finish_movement_reverse BEFORE INSERT ON product_finish_movement FOR EACH ROW
--           WHEN (NEW.id_reversed_movement IS NOT NULL)
-- TABLES:   product_finish_movement (read)
-- LOCKS:    none (the batch is locked by fn_product_finish_apply_movement after the insert)
-- ERRORS:   NOT_FOUND, ALREADY_A_REVERSAL, MOVEMENT_LINKED.

CREATE FUNCTION public.fn_product_finish_movement_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.product_finish_movement%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.product_finish_movement WHERE id_business = NEW.id_business AND id = NEW.id_reversed_movement;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('movement %s not found', NEW.id_reversed_movement), 'product_finish_movement', NEW.id_reversed_movement);
  END IF;
  IF o.id_reversed_movement IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('movement %s is itself a reversal', o.id), 'product_finish_movement', o.id);
  END IF;
  IF o.id_reservation_order IS NOT NULL AND pg_catalog.pg_trigger_depth() = 1 THEN
    PERFORM public.fn_raise('MOVEMENT_LINKED',
      pg_catalog.format('movement %s belongs to an order line; cancel the line instead', o.id), 'product_finish_movement', o.id);
  END IF;
  NEW.id_product_finish := o.id_product_finish;
  NEW.type := o.type;
  NEW.quantity := -o.quantity;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_movement_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_movement_reverse() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_movement_reverse BEFORE INSERT ON public.product_finish_movement
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_movement IS NOT NULL)) EXECUTE FUNCTION public.fn_product_finish_movement_reverse();
