-- fn_business_summary_no_negative_tips() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Nobody can hand out more tip money than customers left (TIP RULE): tips can never be lowered
--           below 0. Tips already below 0 may stay or go up; only the nightly check (app.reconcile = 'on', 0422)
--           may write a negative true value.
--           Inside correct_transaction (app.money_check_at_end = 'on', 0270) it waits: the correction checks the final tips
--           itself (CORRECTION CHECKED AT THE END RULE). Example: a cash tip already handed out, fixed to card: taking the cash
--           tip out first made tips −5,000 for a moment, and the right fix was refused.
-- KIND:     GUARD
-- ATTACHED: trg_business_summary_no_negative_tips BEFORE UPDATE ON business_summary FOR EACH ROW
--           WHEN (NEW.tips < 0 AND NEW.tips < OLD.tips)
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   TIPS_EXCEEDED.

CREATE FUNCTION public.fn_business_summary_no_negative_tips()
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
    RETURN NEW;   -- a correction checks the tips once, on its final result (CORRECTION CHECKED AT THE END RULE, 0270)
  END IF;
  PERFORM public.fn_raise('TIPS_EXCEEDED',
    pg_catalog.format('tips handed out in currency %s (business %s) would be more than collected', NEW.id_currency, NEW.id_business),
    'business_summary', NEW.id_currency);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_summary_no_negative_tips() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_no_negative_tips() FROM PUBLIC;

CREATE TRIGGER trg_business_summary_no_negative_tips BEFORE UPDATE ON public.business_summary
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.tips < 0 AND NEW.tips < OLD.tips)) EXECUTE FUNCTION public.fn_business_summary_no_negative_tips();
