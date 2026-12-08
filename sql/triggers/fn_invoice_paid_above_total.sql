-- fn_invoice_paid_above_total() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  INVOICE PAID ABOVE TOTAL RULE (0254): a supplier invoice's total may never go down below what was already
--           paid on it. Whatever lowers it (a batch deleted, goods returned to the supplier, a batch corrected, a
--           discount, or a row written straight into the table) is refused with OVERPAY: staff record the supplier's
--           refund first (record_invoice_payment, type 'refund'), then make the change. Held by the table, not by each
--           function (DATABASE IS THE GATE RULE). Why: before 0254 only correct_batch and set_discount checked it, so
--           delete_unused_batch and record_return_to_supplier left an invoice paid above its total. Example: Abu Ali's
--           invoice of 100,000 is paid in full; staff delete its unused batch to enter it again under the right
--           product; the invoice said 0 owed, 100,000 paid and "paid", the Suppliers page showed Abu Ali owing us
--           100,000, and the crates entered again on a new invoice looked unpaid, so he could be paid twice.
--           Only the nightly recount (app.reconcile = 'on') is let through: it writes the true values whatever they are.
--           Also when the last batch goes: an invoice paid in advance whose goods are then deleted or all sent back is
--           refused like any other until the supplier's refund is recorded. Why: "no goods left" cannot tell money paid
--           before the goods came (PAYING A SUPPLIER IN ADVANCE) from money paid for goods that were then deleted, and
--           Abu Ali's invoice above has exactly one batch.
--           A total that goes up, or what is paid going up or down, is never checked here (trg_invoice_transaction_overpay
--           checks the money rows).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_invoice_paid_above_total BEFORE UPDATE ON invoice FOR EACH ROW, skips sync pushes,
--           WHEN (NEW.final_total < OLD.final_total AND NEW.amount_paid > NEW.final_total)
-- TABLES:   none (only the invoice row being updated)
-- LOCKS:    none: it reads only NEW, the invoice row the UPDATE that fires it already holds
-- ERRORS:   OVERPAY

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
