-- fn_currency_lock_fields() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A currency's code and decimal places never change once anything uses it: every amount is stored
--           in its smallest unit, so changing decimals would make $50.00 read $5,000. The same for the
--           base row (BASE CURRENCY CHANGE RULE): prices and costs do not block it.
-- KIND:     GUARD
-- ATTACHED: trg_currency_lock_fields BEFORE UPDATE ON currency FOR EACH ROW WHEN code or decimal_places change
-- TABLES:   business, currency (lock), the four money ledgers, invoice, exchange_rate, and through
--           (read)
-- LOCKS:    the business row FOR UPDATE (BASE CURRENCY LOCK), then this currency row FOR UPDATE
-- ERRORS:   CURRENCY_LOCKED.

CREATE FUNCTION public.fn_currency_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.invoice WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.exchange_rate WHERE id_business = NEW.id_business
               AND NEW.id IN (id_currency_from, id_currency_to)) THEN
    PERFORM public.fn_raise('CURRENCY_LOCKED',
      pg_catalog.format('currency %s.%s: code and decimal places cannot change once it is used', NEW.id_business, OLD.code),
      'currency', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_currency_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_currency_lock_fields BEFORE UPDATE ON public.currency
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.code IS DISTINCT FROM NEW.code OR OLD.decimal_places IS DISTINCT FROM NEW.decimal_places)
 ) EXECUTE FUNCTION public.fn_currency_lock_fields();
