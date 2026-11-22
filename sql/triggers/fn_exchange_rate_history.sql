-- fn_exchange_rate_history() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Every rate set is appended to exchange_rate_history (the audit trail of rates).
-- KIND:     COMPUTE
-- ATTACHED: trg_exchange_rate_history AFTER INSERT OR UPDATE ON exchange_rate FOR EACH ROW
-- TABLES:   exchange_rate_history (insert)
-- LOCKS:    none (an insert that depends on nothing)
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_exchange_rate_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.exchange_rate_history (id_business, id_currency_from, id_currency_to, rate, id_staff, changed_at)
  VALUES (NEW.id_business, NEW.id_currency_from, NEW.id_currency_to, NEW.rate, NEW.updated_by_staff, pg_catalog.now());
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_exchange_rate_history() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_exchange_rate_history() FROM PUBLIC;

CREATE TRIGGER trg_exchange_rate_history AFTER INSERT OR UPDATE ON public.exchange_rate
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_exchange_rate_history();
