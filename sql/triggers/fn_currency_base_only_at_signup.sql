-- fn_currency_base_only_at_signup() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Only the first currency of a business, saved by register_business, may be the base. A currency
--           added later as the base would turn every saved price into another currency's units.
-- KIND:     GUARD
-- ATTACHED: trg_currency_base_only_at_signup BEFORE INSERT ON currency FOR EACH ROW WHEN (NEW.is_base)
-- TABLES:   business (lock), currency (read)
-- LOCKS:    the business row FOR UPDATE (BASE CURRENCY LOCK)
-- ERRORS:   BASE_CURRENCY_LOCKED.

CREATE FUNCTION public.fn_currency_base_only_at_signup()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.currency WHERE id_business = NEW.id_business) THEN
    PERFORM public.fn_raise('BASE_CURRENCY_LOCKED',
      pg_catalog.format('business %s already has a base currency', NEW.id_business), 'currency', NULL);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_currency_base_only_at_signup() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_base_only_at_signup() FROM PUBLIC;

CREATE TRIGGER trg_currency_base_only_at_signup BEFORE INSERT ON public.currency
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.is_base)) EXECUTE FUNCTION public.fn_currency_base_only_at_signup();
