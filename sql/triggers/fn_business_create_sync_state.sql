-- fn_business_create_sync_state() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  At sign-up, creates the business's business_sync row (BUSINESS REGISTRATION RULE 1c).
-- KIND:     COMPUTE
-- ATTACHED: trg_business_create_sync_state AFTER INSERT ON business FOR EACH ROW
-- TABLES:   business_sync (insert)
-- LOCKS:    the primary key (ON CONFLICT DO NOTHING)
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_business_create_sync_state()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_sync (id_business) VALUES (NEW.id) ON CONFLICT (id_business) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_create_sync_state() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_create_sync_state() FROM PUBLIC;

CREATE TRIGGER trg_business_create_sync_state AFTER INSERT ON public.business
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_create_sync_state();
