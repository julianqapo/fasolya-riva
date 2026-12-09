-- 0259_removed_supplier_owes_nothing
--
-- RUNS ON: both
-- WHAT:    REMOVED SUPPLIER RULE. A supplier is removed only with no money open with them, in any currency:
--          update_supplier and a new guard on the supplier table (trg_supplier_removed_owes_nothing) refuse it with
--          SUPPLIER_OWED while the business owes them, SUPPLIER_OWES_US while they owe it. And a removed supplier's invoices
--          never change again: a new guard on the invoice table (trg_invoice_supplier_removed_insert,
--          trg_invoice_supplier_removed) refuses a new invoice for them and anything that changes what one is worth or has
--          paid, with SUPPLIER_REMOVED. Only the nightly recount is let through.
-- WHY:     A removed supplier leaves the Suppliers list and its "You owe" total, and their invoices can no longer be opened,
--          so money still open with them was hidden (owner, 2026-12-09). Example: the owner removes Fresh Farms while
--          400,000 IQD is owed; the total drops by 400,000 and nobody can open the invoices to pay them.
-- SAFE:    No table, column or function input changes; no row is touched. The supplier guard looks only at a removal from
--          now on, so a supplier removed before stays as it is; the invoice guard only at what changes from now on. Both
--          skip sync pushes, as every guard does, so the cloud never refuses a row from a shop PC still on the version before
--          (SAFE CONSTRAINT RULE: no two updates needed).
-- MATCHES: sql/rpc/update_supplier.sql; sql/triggers/fn_supplier_removed_owes_nothing.sql; sql/triggers/fn_invoice_supplier_removed.sql;
--          sql/tables/supplier.sql and sql/tables/invoice.sql (TRIGGERS, RULES); sql/RULES.md REMOVED SUPPLIER RULE
CREATE OR REPLACE FUNCTION public.update_supplier(p_id_supplier bigint, p_name text, p_email text, p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_owed boolean; v_owes_us boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');

  SELECT pg_catalog.to_jsonb(s) INTO v_old FROM public.supplier s WHERE s.id_business = l.o_id_business AND s.id = p_id_supplier FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters; a removed supplier is not brought back', 'supplier', p_id_supplier);
  END IF;
  IF p_email IS NOT NULL AND EXISTS (SELECT 1 FROM public.supplier WHERE id_business = l.o_id_business AND pg_catalog.lower(email) = pg_catalog.lower(p_email)
       AND NOT is_deleted AND id <> p_id_supplier) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another supplier has this email', 'supplier', p_id_supplier);
  END IF;
  -- REMOVED SUPPLIER RULE (0259): removed only with no money open with them, in any currency
  IF COALESCE(p_is_deleted, false) AND NOT (v_old ->> 'is_deleted')::boolean THEN
    PERFORM 1 FROM public.business_supplier_summary WHERE id_business = l.o_id_business AND id_supplier = p_id_supplier ORDER BY id_currency FOR SHARE;
    SELECT pg_catalog.bool_or(total_due > 0), pg_catalog.bool_or(total_due < 0) INTO v_owed, v_owes_us
      FROM public.business_supplier_summary WHERE id_business = l.o_id_business AND id_supplier = p_id_supplier;
    IF v_owed THEN
      PERFORM public.fn_raise('SUPPLIER_OWED', 'the business still owes this supplier; pay or write off first', 'supplier', p_id_supplier);
    ELSIF v_owes_us THEN
      PERFORM public.fn_raise('SUPPLIER_OWES_US', 'this supplier still owes money back; record their refund first', 'supplier', p_id_supplier);
    END IF;
  END IF;
  UPDATE public.supplier SET name = pg_catalog.btrim(p_name), email = NULLIF(p_email, ''), is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted),
         is_deleted = COALESCE(p_is_deleted, is_deleted), deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_supplier;
  v_id := p_id_supplier;
  PERFORM public.fn_log(l.o_id_business, 'supplier', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) TO authenticated;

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
    AND (NEW.final_total IS DISTINCT FROM OLD.final_total OR NEW.amount_paid IS DISTINCT FROM OLD.amount_paid))
  EXECUTE FUNCTION public.fn_invoice_supplier_removed();
