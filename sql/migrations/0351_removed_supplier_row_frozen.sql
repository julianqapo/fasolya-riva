-- 0351_removed_supplier_row_frozen
--
-- RUNS ON: both
-- WHAT:    REMOVED SUPPLIER RULE, last part: a guard on the supplier table refuses any change of a removed supplier's own row
--          (SUPPLIER_REMOVED).
-- WHY:     owner, 2026-12-15: nothing about a removed supplier may change. Example: Fresh Farms is removed; a tablet that still
--          had their page open renamed them, and their old invoices showed another name.
-- SAFE:    no table, column or input changes; no row is touched. Removing again answers as before. Skips sync pushes.
-- MATCHES: sql/triggers/fn_supplier_removed_frozen.sql; sql/tables/supplier.sql (TRIGGERS); sql/RULES.md REMOVED SUPPLIER RULE
-- TESTS:   sql_test/attack/75_removed_supplier.sql (RS13)

-- triggers/fn_supplier_removed_frozen.sql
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
