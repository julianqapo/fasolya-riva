-- fn_business_lock_type() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A business's type never changes (trg_business_lock_type in the design notes): it picks the
--           screens, words and address.
-- KIND:     GUARD
-- ATTACHED: trg_business_lock_type BEFORE UPDATE ON business FOR EACH ROW WHEN the type changes
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   BUSINESS_TYPE_LOCKED.

CREATE FUNCTION public.fn_business_lock_type()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('BUSINESS_TYPE_LOCKED', pg_catalog.format('business %s: its business type cannot change', NEW.id), 'business', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_lock_type() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_lock_type() FROM PUBLIC;

CREATE TRIGGER trg_business_lock_type BEFORE UPDATE ON public.business
  FOR EACH ROW WHEN (OLD.id_business_type IS DISTINCT FROM NEW.id_business_type)
  EXECUTE FUNCTION public.fn_business_lock_type();
