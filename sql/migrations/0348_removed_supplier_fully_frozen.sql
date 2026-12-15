-- 0348_removed_supplier_fully_frozen
--
-- RUNS ON: both
-- WHAT:    (1) REMOVED SUPPLIER RULE, third part: a batch received, corrected or deleted on a removed supplier's invoice, a
--          return to them (or its cancel) and a discount on it are refused (SUPPLIER_REMOVED) also when no money moves: new
--          guards on product_finish, product_finish_movement and invoice_discount. (2) NUMBER LIMIT RULE: a product's stock
--          that would pass 99,999,999,999.999 and an invoice that would pass 10^15, in its own or the base currency, are
--          refused with NUMBER_TOO_BIG, never "numeric field overflow".
-- WHY:     owner, 2026-12-15 (inventory audit #8). Example: Fresh Farms is removed, yet 5 free crates could still be added to
--          their invoice 12, and 10 crates corrected to 20 at the same total, because the old guard watches only money.
-- SAFE:    no table, column or input changes; no row is touched. All skip sync pushes, as every guard does. Both codes have their
--          words on the pages already.
-- MATCHES: sql/triggers/fn_removed_supplier_stock_frozen.sql, sql/triggers/fn_product_apply_item_left.sql,
--          sql/triggers/fn_invoice_apply_stock.sql; sql/tables/product_finish.sql, product_finish_movement.sql and
--          invoice_discount.sql (TRIGGERS); sql/RULES.md REMOVED SUPPLIER RULE, NUMBER LIMIT RULE
-- TESTS:   sql_test/attack/75_removed_supplier.sql (RS10-RS12), sql_test/attack/31_number_limits.sql

-- triggers/fn_removed_supplier_stock_frozen.sql
CREATE FUNCTION public.fn_removed_supplier_stock_frozen()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint; v_inv bigint;
BEGIN
  IF TG_TABLE_NAME = 'product_finish_movement' THEN
    v_biz := NEW.id_business;
    SELECT id_invoice INTO v_inv FROM public.product_finish WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
  ELSIF TG_OP = 'DELETE' THEN v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  IF v_inv IS NOT NULL THEN
    PERFORM 1 FROM public.supplier s WHERE s.id_business = v_biz AND s.is_deleted
        AND s.id = (SELECT i.id_supplier FROM public.invoice i WHERE i.id_business = v_biz AND i.id = v_inv) FOR SHARE;
    IF FOUND THEN
      PERFORM public.fn_raise('SUPPLIER_REMOVED', pg_catalog.format('the supplier of invoice %s was removed; nothing on it changes', v_inv), 'invoice', v_inv);
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_removed_supplier_stock_frozen() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_removed_supplier_stock_frozen() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_supplier_removed_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.id_invoice IS NOT NULL) EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
CREATE TRIGGER trg_product_finish_supplier_removed_update BEFORE UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.id_invoice IS NOT NULL
    AND (OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.total_cost IS DISTINCT FROM NEW.total_cost)) EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
CREATE TRIGGER trg_product_finish_supplier_removed_delete BEFORE DELETE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND OLD.id_invoice IS NOT NULL) EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
CREATE TRIGGER trg_product_finish_movement_supplier_removed BEFORE INSERT ON public.product_finish_movement
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.type = 'returned_to_supplier') EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
CREATE TRIGGER trg_invoice_discount_supplier_removed BEFORE INSERT OR UPDATE OR DELETE ON public.invoice_discount
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)) EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();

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

-- triggers/fn_invoice_apply_stock.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_apply_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; d_total numeric := 0; d_base numeric := 0;
  b public.product_finish%ROWTYPE; v_net numeric; v_old_base numeric; v_new_base numeric;
  v_total numeric; v_base numeric;
BEGIN
  IF TG_TABLE_NAME = 'product_finish_movement' THEN                      -- B: a return
    SELECT * INTO b FROM public.product_finish WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
    IF b.id_invoice IS NULL THEN RETURN NULL; END IF;
    -- net includes this movement (AFTER INSERT). The invoice moves by the change in the one rounded share.
    SELECT COALESCE(SUM(quantity), 0) INTO v_net FROM public.product_finish_movement
     WHERE id_business = NEW.id_business AND id_product_finish = NEW.id_product_finish AND type = 'returned_to_supplier';
    d_total := -(pg_catalog.round(v_net * b.total_cost / b.quantity, 3)
               - pg_catalog.round((v_net - NEW.quantity) * b.total_cost / b.quantity, 3));
    d_base  := -pg_catalog.round(NEW.quantity * b.cost_base, 3);
    v_biz := NEW.id_business; v_inv := b.id_invoice;
  ELSIF TG_OP = 'INSERT' THEN                                             -- A: batch saved
    d_total := NEW.total_cost;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base, 3);
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  ELSIF TG_OP = 'DELETE' THEN                                             -- A: batch deleted
    d_total := -OLD.total_cost;
    d_base  := -pg_catalog.round(OLD.quantity * OLD.cost_base, 3);
    v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE                                                                    -- C: corrected batch
    SELECT COALESCE(SUM(quantity), 0),
           COALESCE(SUM(pg_catalog.round(quantity * OLD.cost_base, 3)), 0),
           COALESCE(SUM(pg_catalog.round(quantity * NEW.cost_base, 3)), 0)
      INTO v_net, v_old_base, v_new_base FROM public.product_finish_movement
     WHERE id_business = NEW.id_business AND id_product_finish = NEW.id AND type = 'returned_to_supplier';
    d_total := NEW.total_cost - OLD.total_cost
             + pg_catalog.round(v_net * OLD.total_cost / OLD.quantity, 3)
             - pg_catalog.round(v_net * NEW.total_cost / NEW.quantity, 3);
    d_base := pg_catalog.round(NEW.quantity * NEW.cost_base, 3)
            - pg_catalog.round(OLD.quantity * OLD.cost_base, 3)
            + v_old_base - v_new_base;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  SELECT total, total_base INTO v_total, v_base FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
  -- NUMBER LIMIT RULE (0348): each batch is within the limit, their sum, or its worth in the base currency, may not be
  IF d_total > 0 THEN PERFORM public.fn_check_amount(v_total + d_total, 'invoice', v_inv); END IF;
  IF d_base > 0 THEN PERFORM public.fn_check_amount(v_base + d_base, 'invoice', v_inv); END IF;
  UPDATE public.invoice SET total = total + d_total, total_base = total_base + d_base
   WHERE id_business = v_biz AND id = v_inv;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_apply_stock() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_apply_stock() FROM PUBLIC;
