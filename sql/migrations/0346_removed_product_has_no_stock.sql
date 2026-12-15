-- 0346_removed_product_has_no_stock
--
-- RUNS ON: both
-- WHAT:    REMOVED PRODUCT RULE. (1) A new guard on the product table (trg_product_removed_has_no_stock) refuses removing a
--          product while anything of it is left in stock (PRODUCT_HAS_STOCK). (2) fn_product_apply_item_left, which every change
--          of stock passes through, refuses stock going up on a removed product (PRODUCT_REMOVED): a batch received, made or
--          corrected up, a loss cancelled, a line cancelled, items brought back. Only the nightly recount is let through.
-- WHY:     owner, 2026-12-15 (inventory audit #7): a removed product leaves Inventory, so its stock could no longer be written
--          off or sent back, while the supplier's invoice still counted it. Example: Cola removed with 10 cans left; or Cola
--          removed at 0, then the damage of 10 cans cancelled: 10 cans in stock that no screen shows.
-- SAFE:    no table, column or function input changes; no row is touched. A product removed before with stock left stays as it is
--          and its stock can still go down. Both skip sync pushes, as every guard does, so the cloud never refuses a row from a
--          shop PC still on the version before. An app one version back shows its general message for the two new codes.
-- MATCHES: sql/triggers/fn_product_removed_has_no_stock.sql, sql/triggers/fn_product_apply_item_left.sql; sql/tables/product.sql
--          (TRIGGERS, RULES); sql/RULES.md REMOVED PRODUCT RULE
-- TESTS:   sql_test/attack/107_removed_product.sql

-- triggers/fn_product_removed_has_no_stock.sql
CREATE FUNCTION public.fn_product_removed_has_no_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.item_left > 0 OR EXISTS (SELECT 1 FROM public.product_finish WHERE id_business = NEW.id_business AND id_product = NEW.id AND item_left > 0) THEN
    PERFORM public.fn_raise('PRODUCT_HAS_STOCK', pg_catalog.format('product %s still has %s in stock; take it out first', NEW.id, NEW.item_left),
      'product', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_removed_has_no_stock() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_removed_has_no_stock() FROM PUBLIC;

CREATE TRIGGER trg_product_removed_has_no_stock BEFORE UPDATE ON public.product
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NOT OLD.is_deleted AND NEW.is_deleted)
  EXECUTE FUNCTION public.fn_product_removed_has_no_stock();

-- triggers/fn_product_apply_item_left.sql
CREATE OR REPLACE FUNCTION public.fn_product_apply_item_left()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d numeric;
  r public.product_finish%ROWTYPE;
  v_removed boolean;
BEGIN
  IF TG_OP = 'INSERT' THEN d := NEW.item_left; r := NEW;
  ELSIF TG_OP = 'DELETE' THEN d := -OLD.item_left; r := OLD;
  ELSE d := NEW.item_left - OLD.item_left; r := NEW;
  END IF;
  UPDATE public.product SET item_left = item_left + d WHERE id_business = r.id_business AND id = r.id_product
  RETURNING is_deleted INTO v_removed;
  IF v_removed AND d > 0 AND COALESCE(pg_catalog.current_setting('app.reconcile', true), '') <> 'on' THEN
    PERFORM public.fn_raise('PRODUCT_REMOVED', pg_catalog.format('product %s was removed; nothing goes back into its stock', r.id_product),
      'product', r.id_product);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_product_apply_item_left() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_apply_item_left() FROM PUBLIC;
