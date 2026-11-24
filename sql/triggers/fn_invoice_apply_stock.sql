-- fn_invoice_apply_stock() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Adds or takes off one row's value on its invoice (sql/tables/invoice.sql, RULES):
--           A a batch saved (+) or deleted (−); B a return to the supplier (−; a cancelled return adds
--           back); C correct_batch changed a batch's quantity or total (the batch and each of its returns
--           redone at the new values, each rounded on its own). total counts each batch at its total_cost,
--           exactly as on the supplier's paper, and a return at its share of it, ROUND(units × total_cost ÷
--           quantity) (BATCH TOTAL RULE); total_base, the stock cost, stays quantity × cost_base.
-- KIND:     COMPUTE
-- ATTACHED: A: trg_product_finish_invoice_insert AFTER INSERT / trg_product_finish_invoice_delete AFTER DELETE
--           ON product_finish (with an invoice); C: trg_product_finish_invoice_update AFTER UPDATE ON
--           product_finish (quantity, total_cost or cost_base changed); B: trg_product_finish_movement_invoice AFTER
--           INSERT ON product_finish_movement WHEN returned_to_supplier
-- TABLES:   invoice (update), product_finish, product_finish_movement (read)
-- LOCKS:    the invoice row FOR UPDATE
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_invoice_apply_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; d_total bigint := 0; d_base bigint := 0;
  b public.product_finish%ROWTYPE; m record;
BEGIN
  IF TG_TABLE_NAME = 'product_finish_movement' THEN                      -- B: a return
    SELECT * INTO b FROM public.product_finish WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
    IF b.id_invoice IS NULL THEN RETURN NULL; END IF;
    d_total := -pg_catalog.round(NEW.quantity * b.total_cost / b.quantity)::bigint;
    d_base  := -pg_catalog.round(NEW.quantity * b.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := b.id_invoice;
  ELSIF TG_OP = 'INSERT' THEN                                             -- A: batch saved
    d_total := NEW.total_cost;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  ELSIF TG_OP = 'DELETE' THEN                                             -- A: batch deleted
    d_total := -OLD.total_cost;
    d_base  := -pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint;
    v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE                                                                    -- C: corrected batch
    d_total := NEW.total_cost - OLD.total_cost;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint - pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint;
    FOR m IN SELECT quantity FROM public.product_finish_movement
              WHERE id_business = NEW.id_business AND id_product_finish = NEW.id AND type = 'returned_to_supplier' LOOP
      d_total := d_total + pg_catalog.round(m.quantity * OLD.total_cost / OLD.quantity)::bigint
                         - pg_catalog.round(m.quantity * NEW.total_cost / NEW.quantity)::bigint;
      d_base  := d_base + pg_catalog.round(m.quantity * OLD.cost_base)::bigint - pg_catalog.round(m.quantity * NEW.cost_base)::bigint;
    END LOOP;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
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
