-- fn_supplier_summary_recompute() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Keeps what is owed to a supplier in one currency (business_supplier_summary) equal to the
--           sum of its invoices' final_total − amount_paid, and the same at each invoice's own rate.
-- KIND:     COMPUTE
-- ATTACHED: trg_invoice_supplier_summary AFTER UPDATE ON invoice FOR EACH ROW WHEN final_total or amount_paid change
-- TABLES:   business_supplier_summary (lock, update), invoice (read)
-- LOCKS:    the summary row FOR UPDATE
-- ERRORS:   none.

CREATE FUNCTION public.fn_supplier_summary_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_due numeric; v_due_base numeric;
BEGIN
  PERFORM 1 FROM public.business_supplier_summary
   WHERE id_business = NEW.id_business AND id_supplier = NEW.id_supplier AND id_currency = NEW.id_currency FOR UPDATE;
  SELECT COALESCE(SUM(final_total - amount_paid), 0), COALESCE(SUM(final_total_base - amount_paid_base), 0)
    INTO v_due, v_due_base
    FROM public.invoice WHERE id_business = NEW.id_business AND id_supplier = NEW.id_supplier AND id_currency = NEW.id_currency;
  UPDATE public.business_supplier_summary SET total_due = v_due, total_due_base = v_due_base
   WHERE id_business = NEW.id_business AND id_supplier = NEW.id_supplier AND id_currency = NEW.id_currency;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_supplier_summary_recompute() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_supplier_summary_recompute() FROM PUBLIC;

CREATE TRIGGER trg_invoice_supplier_summary AFTER UPDATE ON public.invoice
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.final_total IS DISTINCT FROM NEW.final_total OR OLD.amount_paid IS DISTINCT FROM NEW.amount_paid)
 ) EXECUTE FUNCTION public.fn_supplier_summary_recompute();
