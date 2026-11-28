-- fn_currency_lock_base() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  BASE CURRENCY NEVER CHANGES: the base row always stays the base (is_base never goes false).
--           Changing which code the base is happens only by editing that row while nothing is saved
--           (fn_currency_lock_fields).
-- KIND:     GUARD
-- ATTACHED: trg_currency_lock_base BEFORE UPDATE OF is_base ON currency FOR EACH ROW WHEN is_base changes
-- TABLES:   business (lock)
-- LOCKS:    the business row FOR UPDATE (BASE CURRENCY LOCK)
-- ERRORS:   BASE_CURRENCY_LOCKED.

CREATE FUNCTION public.fn_currency_lock_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  PERFORM public.fn_raise('BASE_CURRENCY_LOCKED',
    pg_catalog.format('business %s: which currency is the base can never change', NEW.id_business), 'currency', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_currency_lock_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_lock_base() FROM PUBLIC;

CREATE TRIGGER trg_currency_lock_base BEFORE UPDATE OF is_base ON public.currency
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.is_base IS DISTINCT FROM NEW.is_base)) EXECUTE FUNCTION public.fn_currency_lock_base();
