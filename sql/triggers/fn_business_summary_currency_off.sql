-- fn_business_summary_currency_off() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  No money moves in a currency that is turned off: its drawer cash, tips and supplier debt stay as they are
--           (0, since CURRENCY OFF RULE turned it off only once all were 0). Why: a cancel takes no currency of its own; it
--           copies the row's, so cancelling an old dollar expense put $20 back into a drawer nobody could take it out of.
--           Example: Riva turns dollars off on Monday; on Tuesday the cashier cancels Saturday's $20 expense and the dollar
--           drawer shows $20 that "Take out" cannot reach. Now: CURRENCY_INACTIVE, and the owner turns dollars on again in
--           Settings to cancel it (0269).
-- KIND:     GUARD
-- ATTACHED: trg_business_summary_currency_off BEFORE UPDATE ON business_summary FOR EACH ROW WHEN balance, tips or debt
--           changes, except a synced row (the server that saved it checked it) and the nightly recount (app.reconcile)
-- TABLES:   currency (read)
-- LOCKS:    none of its own: the business lock, taken first by every money write and by update_currency, holds back a turn
--           on or off until this write commits
-- ERRORS:   CURRENCY_INACTIVE.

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
