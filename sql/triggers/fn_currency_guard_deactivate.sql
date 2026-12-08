-- fn_currency_guard_deactivate() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A currency stops being offered (is_active goes false) only once nothing is left in it: no cash in the drawer,
--           no tips to hand out, no supplier debt (CURRENCY OFF RULE, 0250). Why: every way to move that money
--           (cash out, tips paid, an invoice paid) takes only an offered currency, so money left in a currency turned off
--           could not be moved until someone thought to turn it back on. Example: Riva stops taking dollars with $200 in the
--           drawer; at closing, "Take out $200" answered "Currency not found". The same totals as trg_currency_guard_delete.
-- KIND:     GUARD
-- ATTACHED: trg_currency_guard_deactivate BEFORE UPDATE ON currency FOR EACH ROW WHEN is_active goes from true to false
-- TABLES:   business_summary, business_supplier_summary (read)
-- LOCKS:    none of its own: the business lock, which every money write takes first (fn_block_on_lockdown, the trigger
--           before this one), holds back any payment or cash move until this change commits
-- ERRORS:   CURRENCY_HAS_MONEY.

CREATE FUNCTION public.fn_currency_guard_deactivate()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.business_summary WHERE id_business = NEW.id_business AND id_currency = NEW.id
               AND (balance <> 0 OR debt <> 0 OR customer_debt <> 0 OR tips <> 0))
  OR EXISTS (SELECT 1 FROM public.business_supplier_summary WHERE id_business = NEW.id_business AND id_currency = NEW.id
               AND (total_due <> 0 OR total_due_base <> 0)) THEN
    PERFORM public.fn_raise('CURRENCY_HAS_MONEY',
      pg_catalog.format('currency %s of business %s still has cash, tips or supplier debt: move it first', NEW.code, NEW.id_business),
      'currency', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_currency_guard_deactivate() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_guard_deactivate() FROM PUBLIC;

CREATE TRIGGER trg_currency_guard_deactivate BEFORE UPDATE ON public.currency
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND OLD.is_active AND NOT NEW.is_active)
  EXECUTE FUNCTION public.fn_currency_guard_deactivate();
