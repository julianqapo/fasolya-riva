-- fn_supplier_removed_frozen() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  REMOVED SUPPLIER RULE, last part (0351): a removed supplier's own row never changes again: not their name, not their
--           email, and they are not brought back. Refused with SUPPLIER_REMOVED. Removing them a second time ("Try again" after a
--           lost reply) changes nothing, so it still answers as the first time. Why: the owner's decision (2026-12-15: "no change
--           should be allowed if the provider is deleted"). Example: Fresh Farms is removed; a tablet that still had their page
--           open renamed them, and their old invoices showed another name.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_supplier_removed_frozen BEFORE UPDATE ON supplier FOR EACH ROW, skips sync pushes, WHEN (OLD.is_deleted and
--           anything in the row changes)
-- TABLES:   none
-- LOCKS:    none of its own (the supplier row is held by the UPDATE that fires it)
-- ERRORS:   SUPPLIER_REMOVED

CREATE FUNCTION public.fn_supplier_removed_frozen()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('SUPPLIER_REMOVED', pg_catalog.format('supplier %s was removed; nothing about them changes', OLD.id), 'supplier', OLD.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_supplier_removed_frozen() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_supplier_removed_frozen() FROM PUBLIC;

CREATE TRIGGER trg_supplier_removed_frozen BEFORE UPDATE ON public.supplier
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND OLD.is_deleted AND OLD.* IS DISTINCT FROM NEW.*)
  EXECUTE FUNCTION public.fn_supplier_removed_frozen();
