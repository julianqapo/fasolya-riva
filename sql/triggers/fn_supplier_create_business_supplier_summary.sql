-- fn_supplier_create_business_supplier_summary() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A new supplier gets one zero summary row per currency of the business.
-- KIND:     COMPUTE
-- ATTACHED: trg_supplier_create_business_supplier_summary AFTER INSERT ON supplier FOR EACH ROW
-- TABLES:   business_supplier_summary (insert), currency (read)
-- LOCKS:    the UNIQUE key (ON CONFLICT DO NOTHING)
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_supplier_create_business_supplier_summary()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_supplier_summary (id_business, id_supplier, id_currency)
  SELECT NEW.id_business, NEW.id, c.id FROM public.currency c WHERE c.id_business = NEW.id_business
  ON CONFLICT (id_business, id_supplier, id_currency) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_supplier_create_business_supplier_summary() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_supplier_create_business_supplier_summary() FROM PUBLIC;

CREATE TRIGGER trg_supplier_create_business_supplier_summary AFTER INSERT ON public.supplier
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_supplier_create_business_supplier_summary();
