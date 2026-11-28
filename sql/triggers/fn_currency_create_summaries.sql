-- fn_currency_create_summaries() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A new currency gets its drawer row (business_summary) and one zero row per existing supplier
--           (business_supplier_summary), so no total is ever missing for it.
-- KIND:     COMPUTE
-- ATTACHED: trg_currency_create_summaries AFTER INSERT ON currency FOR EACH ROW
-- TABLES:   business_summary, business_supplier_summary (insert), supplier (read)
-- LOCKS:    the UNIQUE keys (ON CONFLICT DO NOTHING)
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_currency_create_summaries()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_summary (id_business, id_currency) VALUES (NEW.id_business, NEW.id)
  ON CONFLICT (id_business, id_currency) DO NOTHING;
  INSERT INTO public.business_supplier_summary (id_business, id_supplier, id_currency)
  SELECT NEW.id_business, s.id, NEW.id FROM public.supplier s WHERE s.id_business = NEW.id_business
  ON CONFLICT (id_business, id_supplier, id_currency) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_currency_create_summaries() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_create_summaries() FROM PUBLIC;

CREATE TRIGGER trg_currency_create_summaries AFTER INSERT ON public.currency
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_currency_create_summaries();
