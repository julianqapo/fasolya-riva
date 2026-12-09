-- fn_supplier_removed_owes_nothing() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  REMOVED SUPPLIER RULE (0259), first half: a supplier is removed only once no money is open with them, in any
--           currency. Refused with SUPPLIER_OWED while the business still owes them something (any
--           business_supplier_summary.total_due above 0), else SUPPLIER_OWES_US while they still owe the business money
--           (paid in advance, or goods sent back before their refund: a total_due below 0). Staff pay, write off or record
--           the supplier's refund first. Held by the table (DATABASE IS THE GATE RULE); update_supplier checks the same
--           first. Why: a removed supplier leaves the Suppliers list and its "You owe" total, and their invoices can no
--           longer be opened, so the money was hidden. Example: the owner removes Fresh Farms while 400,000 IQD is owed;
--           the total drops by 400,000 and nobody can open the invoices to pay them.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_supplier_removed_owes_nothing BEFORE UPDATE ON supplier FOR EACH ROW, skips sync pushes,
--           WHEN (NOT OLD.is_deleted AND NEW.is_deleted)
-- TABLES:   business_supplier_summary (read)
-- LOCKS:    the supplier row (held by the UPDATE that fires it) → its business_supplier_summary rows FOR SHARE, so a
--           payment, a batch or a cancel saving at the same second is waited for and its total counted (LOCK BEFORE READ)
-- ERRORS:   SUPPLIER_OWED, SUPPLIER_OWES_US
CREATE FUNCTION public.fn_supplier_removed_owes_nothing()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_owed boolean; v_owes_us boolean;
BEGIN
  PERFORM 1 FROM public.business_supplier_summary WHERE id_business = NEW.id_business AND id_supplier = NEW.id ORDER BY id_currency FOR SHARE;
  SELECT pg_catalog.bool_or(total_due > 0), pg_catalog.bool_or(total_due < 0) INTO v_owed, v_owes_us
    FROM public.business_supplier_summary WHERE id_business = NEW.id_business AND id_supplier = NEW.id;
  IF v_owed THEN
    PERFORM public.fn_raise('SUPPLIER_OWED', pg_catalog.format('supplier %s is still owed money; pay or write off first', NEW.id), 'supplier', NEW.id);
  ELSIF v_owes_us THEN
    PERFORM public.fn_raise('SUPPLIER_OWES_US', pg_catalog.format('supplier %s still owes money back; record their refund first', NEW.id), 'supplier', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_supplier_removed_owes_nothing() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_supplier_removed_owes_nothing() FROM PUBLIC;

CREATE TRIGGER trg_supplier_removed_owes_nothing BEFORE UPDATE ON public.supplier
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NOT OLD.is_deleted AND NEW.is_deleted)
  EXECUTE FUNCTION public.fn_supplier_removed_owes_nothing();
