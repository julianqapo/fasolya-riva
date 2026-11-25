-- fn_product_apply_item_left() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Keeps product.item_left = the sum of its batches' item_left by adding each batch's change, so
--           it costs the same with 3 batches or 3,000 and a product with no batch stays 0.
-- KIND:     COMPUTE
-- ATTACHED: trg_product_finish_item_left_insert AFTER INSERT, trg_product_finish_item_left_delete AFTER
--           DELETE, trg_product_finish_item_left_update AFTER UPDATE WHEN item_left changes, ON product_finish
-- TABLES:   product (update)
-- LOCKS:    the product row, by the one-statement UPDATE. Callers lock that product before any batch.
-- ERRORS:   none (the CHECK item_left >= 0 is the backstop).

CREATE FUNCTION public.fn_product_apply_item_left()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d numeric;
  r public.product_finish%ROWTYPE;
BEGIN
  IF TG_OP = 'INSERT' THEN d := NEW.item_left; r := NEW;
  ELSIF TG_OP = 'DELETE' THEN d := -OLD.item_left; r := OLD;
  ELSE d := NEW.item_left - OLD.item_left; r := NEW;
  END IF;
  UPDATE public.product SET item_left = item_left + d WHERE id_business = r.id_business AND id = r.id_product;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_product_apply_item_left() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_apply_item_left() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_item_left_insert AFTER INSERT ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_apply_item_left();
CREATE TRIGGER trg_product_finish_item_left_delete AFTER DELETE ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_apply_item_left();
CREATE TRIGGER trg_product_finish_item_left_update AFTER UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.item_left IS DISTINCT FROM NEW.item_left)) EXECUTE FUNCTION public.fn_product_apply_item_left();
