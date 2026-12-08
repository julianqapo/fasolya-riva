-- 0254_invoice_paid_above_total
--
-- RUNS ON: both
-- WHAT:    INVOICE PAID ABOVE TOTAL RULE. A new guard on the invoice table, trg_invoice_paid_above_total
--          (fn_invoice_paid_above_total): a supplier invoice's total may never go down below what was already paid on it.
--          Deleting a batch (delete_unused_batch), returning goods to the supplier (record_return_to_supplier), correcting a
--          batch (correct_batch), a discount (set_discount) and a row written straight into the table are all refused with
--          OVERPAY until staff record the supplier's refund (record_invoice_payment, type 'refund'). Only the nightly recount
--          is let through.
-- WHY:     Only correct_batch and set_discount checked it, inside the function (a rule held only by a function is a bug:
--          DATABASE IS THE GATE RULE). Example: Abu Ali's invoice of 100,000 is paid in full; staff delete its unused batch
--          to enter it again under the right product; the invoice said 0 owed, 100,000 paid and "paid", the Suppliers page
--          showed Abu Ali owing us 100,000, and the crates entered again on a new invoice looked unpaid. Returning 5 of 10
--          paid crates did the same with 50,000.
-- SAFE:    No table, column or function input changes; no row is touched. The guard looks only at a total that goes down
--          from now on, so an invoice already paid above its total stays as it is until its total goes down again. It skips
--          sync pushes (as every guard does), so the cloud never refuses a row from a shop PC still on the version before
--          (SAFE CONSTRAINT RULE: no two updates needed).
-- MATCHES: sql/triggers/fn_invoice_paid_above_total.sql; sql/tables/invoice.sql (TRIGGERS); sql/RULES.md INVOICE PAID ABOVE
--          TOTAL RULE
CREATE FUNCTION public.fn_invoice_paid_above_total()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF COALESCE(pg_catalog.current_setting('app.reconcile', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  PERFORM public.fn_raise('OVERPAY', pg_catalog.format(
    'invoice %s would be paid %s on a total of %s; record the supplier''s refund first', NEW.id, NEW.amount_paid, NEW.final_total),
    'invoice', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_paid_above_total() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_paid_above_total() FROM PUBLIC;

CREATE TRIGGER trg_invoice_paid_above_total BEFORE UPDATE ON public.invoice
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.final_total < OLD.final_total AND NEW.amount_paid > NEW.final_total)
  EXECUTE FUNCTION public.fn_invoice_paid_above_total();
