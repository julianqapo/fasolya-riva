-- fn_currency_guard_delete() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A currency may be deleted only when it is not the base and all its totals are 0; then its
--           all-zero summary rows go with it (ON DELETE CASCADE). Any money row still using it blocks the
--           delete through its own foreign key.
-- KIND:     GUARD
-- ATTACHED: trg_currency_guard_delete BEFORE DELETE ON currency FOR EACH ROW
-- TABLES:   business_summary, business_supplier_summary (read)
-- LOCKS:    none (the delete holds the currency row)
-- ERRORS:   BASE_CURRENCY_DELETE, CURRENCY_IN_USE.

CREATE FUNCTION public.fn_currency_guard_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.is_base THEN
    PERFORM public.fn_raise('BASE_CURRENCY_DELETE',
      pg_catalog.format('currency %s is the base currency of business %s and cannot be deleted', OLD.code, OLD.id_business), 'currency', OLD.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business_summary WHERE id_business = OLD.id_business AND id_currency = OLD.id
               AND (balance <> 0 OR debt <> 0 OR customer_debt <> 0 OR tips <> 0))
  OR EXISTS (SELECT 1 FROM public.business_supplier_summary WHERE id_business = OLD.id_business AND id_currency = OLD.id
               AND (total_due <> 0 OR total_due_base <> 0)) THEN
    PERFORM public.fn_raise('CURRENCY_IN_USE',
      pg_catalog.format('currency %s of business %s still has totals that are not 0', OLD.code, OLD.id_business), 'currency', OLD.id);
  END IF;
  RETURN OLD;
END
$$;
ALTER FUNCTION public.fn_currency_guard_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_guard_delete() FROM PUBLIC;

CREATE TRIGGER trg_currency_guard_delete BEFORE DELETE ON public.currency
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_currency_guard_delete();
