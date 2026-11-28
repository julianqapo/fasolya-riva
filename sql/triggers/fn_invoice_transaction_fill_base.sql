-- fn_invoice_transaction_fill_base() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Sets a supplier money row's rate (today's, fn_current_rate), its base amount, and how much of
--           the invoice it settles in the invoice's currency (INVOICE SETTLEMENT RULE), with the rounding
--           cap for the payment that settles the invoice. A cancellation row is filled by its reverse
--           trigger instead.
-- KIND:     COMPUTE
-- ATTACHED: trg_invoice_transaction_fill_base BEFORE INSERT ON invoice_transaction FOR EACH ROW
--           WHEN (NEW.id_reversed_transaction IS NULL)
-- TABLES:   business (lock), currency, exchange_rate, invoice (read)
-- LOCKS:    the business row FOR KEY SHARE (BASE CURRENCY LOCK), the rate FOR SHARE (fn_current_rate), the
--           invoice row FOR UPDATE
-- ERRORS:   NOT_FOUND, RATE_MISSING, NUMBER_TOO_BIG (an amount above 10^15, NUMBER LIMIT RULE, 0144).

CREATE FUNCTION public.fn_invoice_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pay_dec integer; v_base_dec integer; v_inv_cur bigint; v_inv_dec integer; v_left bigint; v_inv_rate numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  SELECT ci.decimal_places, cb.decimal_places INTO v_pay_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = NEW.id_currency;
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate, v_pay_dec, v_base_dec);
  SELECT i.id_currency, ci.decimal_places, i.final_total - i.amount_paid INTO v_inv_cur, v_inv_dec, v_left
    FROM public.invoice i JOIN public.currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
   WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice
     FOR UPDATE OF i;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
  END IF;
  IF NEW.id_currency = v_inv_cur THEN
    NEW.amount_in_invoice_currency := NEW.amount;
  ELSE
    v_inv_rate := public.fn_current_rate(NEW.id_business, v_inv_cur);
    NEW.amount_in_invoice_currency := public.fn_from_base(NEW.amount_in_base_currency, v_inv_rate, v_base_dec, v_inv_dec);
    IF NEW.type = 'payment' AND NEW.amount_in_invoice_currency > v_left
       AND public.fn_from_base(public.fn_to_base(NEW.amount - 1, NEW.exchange_rate, v_pay_dec, v_base_dec),
                               v_inv_rate, v_base_dec, v_inv_dec) < v_left THEN
      NEW.amount_in_invoice_currency := v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_fill_base() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_fill_base BEFORE INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_transaction IS NULL)) EXECUTE FUNCTION public.fn_invoice_transaction_fill_base();
