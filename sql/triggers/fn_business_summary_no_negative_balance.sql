-- fn_business_summary_no_negative_balance() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  The drawer can never be lowered below 0: a refund, expense or supplier payment bigger than the
--           cash in that currency's drawer is refused. A drawer already below 0 may stay or go up. Only
--           the nightly check (app.reconcile = 'on') may write the true value even when it is lower.
--           Inside correct_transaction (app.money_check_at_end = 'on', 0270) it waits: the correction checks the final drawer
--           itself, since taking the old row out and putting the new one in can dip below 0 halfway (CORRECTION CHECKED AT
--           THE END RULE).
-- KIND:     GUARD
-- ATTACHED: trg_business_summary_no_negative_balance BEFORE UPDATE ON business_summary FOR EACH ROW
--           WHEN (NEW.balance < 0 AND NEW.balance < OLD.balance)
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   INSUFFICIENT_FUNDS.

CREATE FUNCTION public.fn_business_summary_no_negative_balance()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF COALESCE(pg_catalog.current_setting('app.reconcile', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  IF COALESCE(pg_catalog.current_setting('app.money_check_at_end', true), '') = 'on' THEN
    RETURN NEW;   -- a correction checks the drawer once, on its final result (CORRECTION CHECKED AT THE END RULE, 0270)
  END IF;
  PERFORM public.fn_raise('INSUFFICIENT_FUNDS',
    pg_catalog.format('insufficient funds in currency %s (business %s): the drawer would be %s', NEW.id_currency, NEW.id_business, NEW.balance),
    'business_summary', NEW.id_currency);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_summary_no_negative_balance() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_no_negative_balance() FROM PUBLIC;

CREATE TRIGGER trg_business_summary_no_negative_balance BEFORE UPDATE ON public.business_summary
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.balance < 0 AND NEW.balance < OLD.balance)) EXECUTE FUNCTION public.fn_business_summary_no_negative_balance();
