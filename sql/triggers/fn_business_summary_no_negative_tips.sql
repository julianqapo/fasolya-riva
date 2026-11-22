-- fn_business_summary_no_negative_tips() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Nobody can hand out more tip money than customers left (TIP RULE).
-- KIND:     GUARD
-- ATTACHED: trg_business_summary_no_negative_tips BEFORE UPDATE ON business_summary FOR EACH ROW
--           WHEN (NEW.tips < 0 AND OLD.tips >= 0)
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
  PERFORM public.fn_raise('TIPS_EXCEEDED',
    pg_catalog.format('tips handed out in currency %s (business %s) would be more than collected', NEW.id_currency, NEW.id_business),
    'business_summary', NEW.id_currency);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_summary_no_negative_tips() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_no_negative_tips() FROM PUBLIC;

CREATE TRIGGER trg_business_summary_no_negative_tips BEFORE UPDATE ON public.business_summary
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.tips < 0 AND OLD.tips >= 0)) EXECUTE FUNCTION public.fn_business_summary_no_negative_tips();
