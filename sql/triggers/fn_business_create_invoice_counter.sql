-- fn_business_create_invoice_counter() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  At sign-up, creates the business's invoice counter at 0, so the row always exists before the
--           first invoice (BUSINESS REGISTRATION RULE 1b).
-- KIND:     COMPUTE
-- ATTACHED: trg_business_create_invoice_counter AFTER INSERT ON business FOR EACH ROW
-- TABLES:   business_invoice_counter (insert)
-- LOCKS:    the UNIQUE (id_business) rule (ON CONFLICT DO NOTHING)
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_business_create_invoice_counter()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_invoice_counter (id, id_business, counter)
  VALUES (NEW.id, NEW.id, 0)
  ON CONFLICT (id_business) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_create_invoice_counter() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_create_invoice_counter() FROM PUBLIC;

CREATE TRIGGER trg_business_create_invoice_counter AFTER INSERT ON public.business
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_create_invoice_counter();
