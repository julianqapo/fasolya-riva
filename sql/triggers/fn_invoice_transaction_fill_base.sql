-- fn_invoice_transaction_fill_base() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Sets a supplier money row's rate (today's, fn_current_rate), its base amount, and how much of
--           the invoice it settles in the invoice's currency (INVOICE SETTLEMENT RULE), with the rounding
--           cap for the payment, write-off (0433) or refund (0436) in another currency (CENT STEP RULE:
--           one cent less would not cover what is left or what was paid in money). A cancellation row is
--           filled by its reverse trigger instead.
-- KIND:     COMPUTE
-- ATTACHED: trg_invoice_transaction_fill_base BEFORE INSERT ON invoice_transaction FOR EACH ROW
--           WHEN (NEW.id_reversed_transaction IS NULL)
-- TABLES:   business (lock), exchange_rate, invoice, invoice_transaction (read)
-- LOCKS:    the business row FOR KEY SHARE (BASE CURRENCY LOCK), the rate FOR SHARE (fn_current_rate), the
--           invoice row FOR UPDATE
-- ERRORS:   NOT_FOUND, RATE_MISSING, INVALID_VALUE (amount converts to 0 in base or invoice currency, 0421), NUMBER_TOO_BIG (an amount above 10^15, NUMBER LIMIT RULE, 0144).

CREATE FUNCTION public.fn_invoice_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv_cur bigint; v_left numeric; v_inv_rate numeric; v_base numeric; v_inv_amt numeric; v_refundable numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  PERFORM public.fn_check_amount(v_base, 'invoice_transaction', NULL);     -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'invoice_transaction', NULL);
  END IF;
  NEW.amount_in_base_currency := v_base;
  SELECT i.id_currency, i.final_total - i.amount_paid INTO v_inv_cur, v_left
    FROM public.invoice i
   WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice
     FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
  END IF;
  IF NEW.id_currency = v_inv_cur THEN
    NEW.amount_in_invoice_currency := NEW.amount;
  ELSE
    v_inv_rate := public.fn_current_rate(NEW.id_business, v_inv_cur);
    v_inv_amt := public.fn_from_base(v_base, v_inv_rate);
    IF NEW.amount <> 0 AND v_inv_amt = 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the invoice currency', 'invoice_transaction', NULL);
    END IF;
    -- CENT STEP RULE (0244, 0417, 0433, 0436): a payment or write-off in another currency (with a different rate)
    -- that one cent less would not cover settles exactly what is left; a refund that one cent less would not cover
    -- settles exactly what was paid in money (excluding write-offs)
    IF NEW.type IN ('payment', 'write_off') AND NEW.exchange_rate <> v_inv_rate AND v_left > 0 AND NEW.amount >= 0.01
       AND v_inv_amt > v_left
       AND public.fn_from_base(public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate), v_inv_rate) < v_left THEN
      v_inv_amt := v_left;
    ELSIF NEW.type = 'refund' AND NEW.exchange_rate <> v_inv_rate AND -NEW.amount >= 0.01 THEN
      SELECT LEAST(
               COALESCE(SUM(amount_in_invoice_currency), 0),
               COALESCE(SUM(amount_in_invoice_currency) FILTER (WHERE type IN ('payment', 'refund')), 0)
             )
        INTO v_refundable
        FROM public.invoice_transaction
       WHERE id_business = NEW.id_business AND id_invoice = NEW.id_invoice;
      IF v_refundable > 0 AND -v_inv_amt > v_refundable
         AND public.fn_from_base(public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate), v_inv_rate) < v_refundable THEN
        v_inv_amt := -v_refundable;
      END IF;
    END IF;
    PERFORM public.fn_check_amount(v_inv_amt, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0433)
    NEW.amount_in_invoice_currency := v_inv_amt;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_fill_base() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_fill_base BEFORE INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_transaction IS NULL)) EXECUTE FUNCTION public.fn_invoice_transaction_fill_base();
