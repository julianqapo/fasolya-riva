-- 0250_currency_off_only_when_empty
--
-- RUNS ON: both
-- WHAT:    A new guard on currency: is_active goes from true to false only while the currency's drawer cash, tips and
--          supplier debt are all 0, otherwise CURRENCY_HAS_MONEY (CURRENCY OFF RULE). update_currency's header names the
--          new answer; its body does not change.
-- WHY:     Taking cash out, handing out tips and paying an invoice all take only an offered currency, so money left in a
--          currency turned off could not be moved. Example: Riva stops taking dollars with $200 in the drawer; at closing,
--          "Take out $200" answered "Currency not found" until someone thought to turn dollars back on.
-- SAFE:    Only a change to false is checked, so no saved row is refused: a currency already off with money in it stays as
--          it is, and the owner may turn it back on and move the money. A synced row is not checked again (the same WHEN
--          as trg_currency_guard_delete), so a shop PC still on the version before never stops its sync. No table changes.
-- MATCHES: sql/triggers/fn_currency_guard_deactivate.sql, sql/tables/currency.sql, sql/rpc/update_currency.sql;
--          sql/RULES.md CURRENCY OFF RULE

-- triggers/fn_currency_guard_deactivate.sql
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
