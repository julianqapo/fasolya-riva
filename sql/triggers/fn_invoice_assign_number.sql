-- fn_invoice_assign_number() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  The one writer of invoice numbers (INVOICE NUMBER RULE): adds 1 to the business's counter in
--           one statement and puts the number on the new invoice, overwriting anything sent.
-- KIND:     COMPUTE
-- ATTACHED: trg_invoice_assign_number BEFORE INSERT ON invoice FOR EACH ROW
-- TABLES:   business_invoice_counter (upsert)
-- LOCKS:    the counter row, by the one-statement upsert
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_invoice_assign_number()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_invoice_counter (id, id_business, counter)
  VALUES (NEW.id_business, NEW.id_business, 1)
  ON CONFLICT (id_business) DO UPDATE SET counter = public.business_invoice_counter.counter + 1
  RETURNING counter INTO NEW.inv_num;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_assign_number() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_assign_number() FROM PUBLIC;

CREATE TRIGGER trg_invoice_assign_number BEFORE INSERT ON public.invoice
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_invoice_assign_number();
