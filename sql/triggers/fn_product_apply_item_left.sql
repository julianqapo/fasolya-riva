-- fn_product_apply_item_left() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Keeps product.item_left = the sum of its batches' item_left by adding each batch's change, so
--           it costs the same with 3 batches or 3,000 and a product with no batch stays 0.
--           REMOVED PRODUCT RULE (0346), second half: nothing puts stock back on a removed product. Every way in passes here
--           (a batch received or made, a batch corrected up, a loss cancelled, a line cancelled, items brought back), so it is
--           refused here once, with PRODUCT_REMOVED, and the whole action saves nothing. Stock going down is never refused.
--           Does nothing for the nightly recount (app.reconcile, 0347): fn_reconcile_fix counts the product's total again
--           itself, since adding the change is right only while the product matched the wrong batch. Why (PRODUCT_REMOVED): the
--           units would be in stock where no screen shows them. Example: 10 broken cans are recorded, Cola is removed at 0,
--           then the damage is cancelled: product.item_left 10 on a product nobody can see, sell or write off.
-- KIND:     COMPUTE and GUARD
-- ATTACHED: trg_product_finish_item_left_insert AFTER INSERT, trg_product_finish_item_left_delete AFTER
--           DELETE, trg_product_finish_item_left_update AFTER UPDATE WHEN item_left changes, ON product_finish
-- TABLES:   product (update)
-- LOCKS:    the product row FOR UPDATE, before its total is read (LOCK BEFORE READ). Callers lock that product before any batch.
-- ERRORS:   PRODUCT_REMOVED, NUMBER_TOO_BIG (NUMBER LIMIT RULE) (the CHECK item_left >= 0 is the backstop against going below 0).

CREATE FUNCTION public.fn_product_apply_item_left()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d numeric;
  r public.product_finish%ROWTYPE;
  v_removed boolean; v_left numeric;
BEGIN
  IF COALESCE(pg_catalog.current_setting('app.reconcile', true), '') = 'on' THEN RETURN NULL; END IF;
  IF TG_OP = 'INSERT' THEN d := NEW.item_left; r := NEW;
  ELSIF TG_OP = 'DELETE' THEN d := -OLD.item_left; r := OLD;
  ELSE d := NEW.item_left - OLD.item_left; r := NEW;
  END IF;
  SELECT is_deleted, item_left INTO v_removed, v_left FROM public.product WHERE id_business = r.id_business AND id = r.id_product FOR UPDATE;
  IF v_removed AND d > 0 THEN
    PERFORM public.fn_raise('PRODUCT_REMOVED', pg_catalog.format('product %s was removed; nothing goes back into its stock', r.id_product),
      'product', r.id_product);
  END IF;
  -- NUMBER LIMIT RULE (0348): two batches each within the limit can add up past it
  IF d > 0 AND v_left + d >= 100000000000 THEN
    PERFORM public.fn_raise('NUMBER_TOO_BIG', 'a product holds at most 99,999,999,999.999 units', 'product', r.id_product);
  END IF;
  UPDATE public.product SET item_left = v_left + d WHERE id_business = r.id_business AND id = r.id_product;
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
