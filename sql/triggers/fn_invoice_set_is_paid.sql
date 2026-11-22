-- fn_invoice_set_is_paid() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  The one writer of invoice.is_paid (PAID FLAG RULE): amount_paid >= final_total, both in the
--           invoice's currency.
-- KIND:     COMPUTE
-- ATTACHED: trg_invoice_set_is_paid BEFORE INSERT OR UPDATE ON invoice FOR EACH ROW
-- TABLES:   none (the row itself)
-- LOCKS:    none (it runs inside the row's own update)
-- ERRORS:   none.

CREATE FUNCTION public.fn_invoice_set_is_paid()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  NEW.is_paid := COALESCE(NEW.amount_paid, 0) >= COALESCE(NEW.final_total, 0);
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_set_is_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_set_is_paid() FROM PUBLIC;

CREATE TRIGGER trg_invoice_set_is_paid BEFORE INSERT OR UPDATE ON public.invoice
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_invoice_set_is_paid();
