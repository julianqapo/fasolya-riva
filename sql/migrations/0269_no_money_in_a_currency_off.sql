-- 0269_no_money_in_a_currency_off
--
-- RUNS ON: both
-- WHAT:    A new guard on business_summary: balance, tips and debt of a currency that is turned off may not change
--          (CURRENCY_INACTIVE). A synced row and the nightly recount are not checked.
-- WHY:     A cancel takes no currency of its own, it copies the row's, so cancelling an old expense put money back into a
--          currency nobody could take it out of (CURRENCY OFF RULE). Example: Riva turns dollars off on Monday; on Tuesday
--          the cashier cancels Saturday's $20 expense, and the dollar drawer showed $20 that "Take out" could not reach.
-- SAFE:    No saved row is checked: only a change to the totals. A currency already off with money in it (before 0250) can
--          still be turned on and emptied. A synced row is not checked (the same WHEN as trg_currency_guard_deactivate), so a
--          shop PC still on the version before never stops its sync. No table changes.
-- MATCHES: sql/triggers/fn_business_summary_currency_off.sql; sql/tables/business_summary.sql; sql/RULES.md CURRENCY OFF RULE

-- triggers/fn_business_summary_currency_off.sql
CREATE FUNCTION public.fn_business_summary_currency_off()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF COALESCE(pg_catalog.current_setting('app.reconcile', true), '') = 'on' THEN
    RETURN NEW;   -- the nightly recount writes the true value whatever it is
  END IF;
  IF EXISTS (SELECT 1 FROM public.currency WHERE id_business = NEW.id_business AND id = NEW.id_currency AND NOT is_active) THEN
    PERFORM public.fn_raise('CURRENCY_INACTIVE',
      pg_catalog.format('currency %s of business %s is turned off: turn it on again in Settings to do this', NEW.id_currency, NEW.id_business),
      'currency', NEW.id_currency);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_summary_currency_off() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_currency_off() FROM PUBLIC;

CREATE TRIGGER trg_business_summary_currency_off BEFORE UPDATE ON public.business_summary
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND (NEW.balance IS DISTINCT FROM OLD.balance OR NEW.tips IS DISTINCT FROM OLD.tips OR NEW.debt IS DISTINCT FROM OLD.debt))
  EXECUTE FUNCTION public.fn_business_summary_currency_off();

