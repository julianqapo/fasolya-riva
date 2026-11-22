-- fn_invoice_transaction_reverse() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A cancellation row of a supplier money row copies type, supplier, invoice, currency, rate,
--           method and staff from the original, and every amount × −1 (REVERSAL RULE). The app sends only
--           which row to cancel and a note.
-- KIND:     COMPUTE
-- ATTACHED: trg_invoice_transaction_reverse BEFORE INSERT ON invoice_transaction FOR EACH ROW
--           WHEN (NEW.id_reversed_transaction IS NOT NULL)
-- TABLES:   invoice_transaction (read)
-- LOCKS:    none (the cancel function locks the invoice first)
-- ERRORS:   NOT_FOUND, ALREADY_A_REVERSAL.

CREATE FUNCTION public.fn_invoice_transaction_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.invoice_transaction%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier payment %s not found', NEW.id_reversed_transaction), 'invoice_transaction', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'invoice_transaction', o.id);
  END IF;
  NEW.type := o.type; NEW.id_supplier := o.id_supplier; NEW.id_invoice := o.id_invoice;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.payment_method := o.payment_method;
  NEW.id_staff := o.id_staff; NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  NEW.amount_in_invoice_currency := -o.amount_in_invoice_currency;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_reverse() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_reverse BEFORE INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_transaction IS NOT NULL)) EXECUTE FUNCTION public.fn_invoice_transaction_reverse();
