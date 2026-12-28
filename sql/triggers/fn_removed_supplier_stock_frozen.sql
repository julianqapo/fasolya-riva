-- fn_removed_supplier_stock_frozen() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  REMOVED SUPPLIER RULE (0259), third part (0348): nothing on a removed supplier's invoice changes, also when no money
--           moves. fn_invoice_supplier_removed sees only what an invoice is worth, has paid or its due day; a batch added for
--           nothing, a batch's quantity corrected at the same total, a free batch deleted or sent back, or a discount on an
--           invoice of 0 moved none of them and passed. Refused with SUPPLIER_REMOVED by the rows themselves. Selling, using or
--           writing off what their batches still hold is not stopped: it never touches the invoice. Why: the owner's decision
--           (2026-12-15: "if a supplier is removed, we should not allow any action to it"). Example: Fresh Farms is removed; a
--           tablet that still had invoice 12 open added 5 free crates to it, and 10 crates were corrected to 20.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: all FOR EACH ROW and skipping sync pushes: trg_product_finish_supplier_removed_insert BEFORE INSERT,
--           trg_product_finish_supplier_removed_update BEFORE UPDATE (quantity, total_cost or expiry_date changes) and
--           trg_product_finish_supplier_removed_delete BEFORE DELETE ON product_finish, for a batch with an invoice;
--           trg_product_finish_movement_supplier_removed BEFORE INSERT ON product_finish_movement WHEN returned_to_supplier (and
--           its cancel); trg_invoice_discount_supplier_removed BEFORE INSERT OR UPDATE OR DELETE ON invoice_discount
-- TABLES:   product_finish, invoice, supplier (read)
-- LOCKS:    the supplier row FOR SHARE, so a removal saving at the same second is waited for (LOCK BEFORE READ)
-- ERRORS:   SUPPLIER_REMOVED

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
    AND (OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.total_cost IS DISTINCT FROM NEW.total_cost OR OLD.expiry_date IS DISTINCT FROM NEW.expiry_date)) EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
CREATE TRIGGER trg_product_finish_supplier_removed_delete BEFORE DELETE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND OLD.id_invoice IS NOT NULL) EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
CREATE TRIGGER trg_product_finish_movement_supplier_removed BEFORE INSERT ON public.product_finish_movement
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.type = 'returned_to_supplier') EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
CREATE TRIGGER trg_invoice_discount_supplier_removed BEFORE INSERT OR UPDATE OR DELETE ON public.invoice_discount
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)) EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();
