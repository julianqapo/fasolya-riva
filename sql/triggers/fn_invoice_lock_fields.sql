-- fn_invoice_lock_fields() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  An invoice's supplier, currency, rate and number never change: the base totals and supplier
--           balances were made with them and nothing recalculates them.
-- KIND:     GUARD
-- ATTACHED: trg_invoice_lock_fields BEFORE UPDATE ON invoice FOR EACH ROW WHEN one of them changes
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   INVOICE_LOCKED.

CREATE FUNCTION public.fn_invoice_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('INVOICE_LOCKED',
    pg_catalog.format('invoice %s.%s: supplier, currency, rate and number cannot change', NEW.id_business, NEW.id), 'invoice', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_invoice_lock_fields BEFORE UPDATE ON public.invoice
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.id_supplier IS DISTINCT FROM NEW.id_supplier OR OLD.id_currency IS DISTINCT FROM NEW.id_currency
                     OR OLD.exchange_rate IS DISTINCT FROM NEW.exchange_rate OR OLD.inv_num IS DISTINCT FROM NEW.inv_num)
 ) EXECUTE FUNCTION public.fn_invoice_lock_fields();
