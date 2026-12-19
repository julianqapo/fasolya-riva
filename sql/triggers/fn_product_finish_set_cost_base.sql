-- fn_product_finish_set_cost_base() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  BATCH TOTAL RULE: a batch's total_cost (what the supplier charged for the whole batch, as on the paper) is
--           the source; its cost of one unit is derived from it: cost = total_cost ÷ quantity in the batch's own
--           currency, and cost_base = the same in the base currency (a batch at its invoice's saved rate; one with no
--           invoice, made here before 0371, already base), each rounded once, to 6 decimals (UNIT COST RULE, 0349: a gram of flour at $18
--           for 50 kg costs $0.00036; at 3 decimals it was $0, so the stock was worth nothing and every sale was all profit). A row saved without total_cost (an older test or a
--           direct write) gets quantity × cost. Recomputed with the same saved rate whenever the total, the
--           quantity or one of the derived costs changes (only correct_batch may change them).
-- KIND:     COMPUTE
-- ATTACHED: trg_product_finish_set_cost_base_insert BEFORE INSERT, and
--           trg_product_finish_set_cost_base_update BEFORE UPDATE OF total_cost, quantity, cost, cost_base,
--           ON product_finish FOR EACH ROW
-- TABLES:   business (lock), invoice (read)
-- LOCKS:    the business row FOR KEY SHARE (BASE CURRENCY LOCK)
-- ERRORS:   NOT_FOUND, NUMBER_TOO_BIG (a total or a cost of one above 10^15, NUMBER LIMIT RULE, 0144).

CREATE FUNCTION public.fn_product_finish_set_cost_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rate numeric; v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  -- NUMBER LIMIT RULE (0144): the total and the cost of one are checked before they are saved, so a huge total over a tiny
  -- quantity is refused with its own code, never "numeric field overflow"; the total is a number with 3 digits after the
  -- point (MONEY IS A NUMBER RULE, 0244), the cost of one with 6 (UNIT COST RULE, 0349)
  IF NEW.total_cost IS NULL THEN PERFORM public.fn_check_amount(pg_catalog.round(NEW.quantity * NEW.cost, 3), 'product_finish', NEW.id); END IF;
  NEW.total_cost := COALESCE(NEW.total_cost, pg_catalog.round(NEW.quantity * NEW.cost, 3));
  PERFORM public.fn_check_amount(NEW.total_cost, 'product_finish', NEW.id);
  PERFORM public.fn_check_amount(pg_catalog.round(NEW.total_cost / NEW.quantity, 3), 'product_finish', NEW.id);
  NEW.cost := pg_catalog.round(NEW.total_cost / NEW.quantity, 6);
  IF NEW.id_invoice IS NOT NULL THEN
    SELECT i.exchange_rate INTO v_rate
      FROM public.invoice i
     WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
    END IF;
    -- MONEY MATH RULE: one rounding, from the exact total (not from the rounded cost of one)
    v_base := pg_catalog.round(NEW.total_cost * v_rate / NEW.quantity, 6);
    PERFORM public.fn_check_amount(pg_catalog.round(v_base, 3), 'product_finish', NEW.id);
    NEW.cost_base := v_base;
  ELSE
    NEW.cost_base := NEW.cost;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_set_cost_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_set_cost_base() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_set_cost_base_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_finish_set_cost_base();
CREATE TRIGGER trg_product_finish_set_cost_base_update BEFORE UPDATE OF total_cost, quantity, cost, cost_base ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND (OLD.total_cost IS DISTINCT FROM NEW.total_cost OR OLD.quantity IS DISTINCT FROM NEW.quantity
         OR OLD.cost IS DISTINCT FROM NEW.cost OR OLD.cost_base IS DISTINCT FROM NEW.cost_base))
  EXECUTE FUNCTION public.fn_product_finish_set_cost_base();
