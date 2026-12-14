-- fn_invoice_supplier_removed() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  REMOVED SUPPLIER RULE (0259), second half: the invoices of a removed supplier never change again, so no money
--           can open with them after their removal. A new invoice for them, or anything that changes what one of their
--           invoices is worth or has paid (a batch received, corrected, deleted or sent back, a payment, refund or
--           write-off or its cancel, a discount) or its due day (0322), is refused with SUPPLIER_REMOVED. Held by the table, below every function
--           (DATABASE IS THE GATE RULE). Let through: only the nightly recount (app.reconcile), which writes the true values
--           whatever they are. Why: a refund or a corrected batch on a removed supplier's invoice would make money owed
--           again where no screen shows it. Example: Fresh Farms is removed with every invoice paid; a tablet that still
--           had invoice 12 open records a refund of 50,000 and the business owes them 50,000 again, out of sight.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_invoice_supplier_removed_insert BEFORE INSERT ON invoice FOR EACH ROW, skips sync pushes;
--           trg_invoice_supplier_removed BEFORE UPDATE ON invoice FOR EACH ROW, skips sync pushes,
--           WHEN final_total, amount_paid or due_date changes
-- TABLES:   supplier (read)
-- LOCKS:    the invoice row (held by the UPDATE that fires it) → its supplier row FOR SHARE, so a removal saving at the
--           same second is waited for (LOCK BEFORE READ; lock order: invoice → supplier → business_supplier_summary)
-- ERRORS:   SUPPLIER_REMOVED
CREATE FUNCTION public.fn_invoice_supplier_removed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF COALESCE(pg_catalog.current_setting('app.reconcile', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  IF EXISTS (SELECT 1 FROM public.supplier WHERE id_business = NEW.id_business AND id = NEW.id_supplier AND is_deleted FOR SHARE) THEN
    PERFORM public.fn_raise('SUPPLIER_REMOVED', pg_catalog.format('supplier %s was removed; their invoices do not change', NEW.id_supplier),
      'invoice', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_supplier_removed() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_supplier_removed() FROM PUBLIC;

CREATE TRIGGER trg_invoice_supplier_removed_insert BEFORE INSERT ON public.invoice
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_invoice_supplier_removed();
CREATE TRIGGER trg_invoice_supplier_removed BEFORE UPDATE ON public.invoice
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND (NEW.final_total IS DISTINCT FROM OLD.final_total OR NEW.amount_paid IS DISTINCT FROM OLD.amount_paid
         OR NEW.due_date IS DISTINCT FROM OLD.due_date))
  EXECUTE FUNCTION public.fn_invoice_supplier_removed();
