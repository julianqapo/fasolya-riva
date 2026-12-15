-- fn_invoice_apply_stock() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Adds or takes off one row's value on its invoice (sql/tables/invoice.sql, RULES):
--           A a batch saved (+) or deleted (−); B a return to the supplier (−; a cancelled return adds
--           back); C correct_batch changed a batch's quantity or total (the returns redone at the new
--           total). total counts each batch at its total_cost, exactly as on the supplier's paper. What
--           the returns have taken off is one rounding of the net units returned so far,
--           ROUND(net × total_cost ÷ quantity): each new return subtracts only the change in that figure,
--           so several returns add up to the same as one, and returning the whole batch takes off exactly
--           total_cost (BATCH TOTAL RULE). total_base, the stock cost, stays quantity × cost_base.
-- KIND:     COMPUTE
-- ATTACHED: A: trg_product_finish_invoice_insert AFTER INSERT / trg_product_finish_invoice_delete AFTER DELETE
--           ON product_finish (with an invoice); C: trg_product_finish_invoice_update AFTER UPDATE ON
--           product_finish (quantity, total_cost or cost_base changed); B: trg_product_finish_movement_invoice AFTER
--           INSERT ON product_finish_movement WHEN returned_to_supplier
-- TABLES:   invoice (update), product_finish, product_finish_movement (read)
-- LOCKS:    the invoice row FOR UPDATE
-- ERRORS:   NUMBER_TOO_BIG (the invoice above 10^15, NUMBER LIMIT RULE, 0348).

CREATE FUNCTION public.fn_invoice_apply_stock()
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

CREATE TRIGGER trg_product_finish_invoice_insert AFTER INSERT ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_invoice IS NOT NULL)) EXECUTE FUNCTION public.fn_invoice_apply_stock();
CREATE TRIGGER trg_product_finish_invoice_delete AFTER DELETE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.id_invoice IS NOT NULL)) EXECUTE FUNCTION public.fn_invoice_apply_stock();
CREATE TRIGGER trg_product_finish_invoice_update AFTER UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_invoice IS NOT NULL AND (OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.total_cost IS DISTINCT FROM NEW.total_cost
                                 OR OLD.cost_base IS DISTINCT FROM NEW.cost_base))
 ) EXECUTE FUNCTION public.fn_invoice_apply_stock();
CREATE TRIGGER trg_product_finish_movement_invoice AFTER INSERT ON public.product_finish_movement
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.type = 'returned_to_supplier')) EXECUTE FUNCTION public.fn_invoice_apply_stock();
