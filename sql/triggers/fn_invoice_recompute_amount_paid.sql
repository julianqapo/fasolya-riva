-- fn_invoice_recompute_amount_paid() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  An invoice's amount_paid = what its payments, refunds and write-offs settled in the invoice's
--           own currency, and amount_paid_base = that at the invoice's own rate.
-- KIND:     COMPUTE
-- ATTACHED: trg_invoice_transaction_paid AFTER INSERT ON invoice_transaction FOR EACH ROW (append-only)
-- TABLES:   invoice (lock, update), invoice_transaction, currency (read)
-- LOCKS:    the invoice row FOR UPDATE
-- ERRORS:   none.

CREATE FUNCTION public.fn_invoice_recompute_amount_paid()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE i public.invoice%ROWTYPE; v_paid bigint; v_inv_dec integer; v_base_dec integer;
BEGIN
  SELECT * INTO i FROM public.invoice WHERE id_business = NEW.id_business AND id = NEW.id_invoice FOR UPDATE;
  v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction
                       WHERE id_business = NEW.id_business AND id_invoice = NEW.id_invoice), 0);
  SELECT ci.decimal_places, cb.decimal_places INTO v_inv_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = i.id_currency;
  UPDATE public.invoice SET amount_paid = v_paid,
         amount_paid_base = public.fn_to_base(v_paid, i.exchange_rate, v_inv_dec, v_base_dec)
   WHERE id_business = NEW.id_business AND id = NEW.id_invoice;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_recompute_amount_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_recompute_amount_paid() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_paid AFTER INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_invoice_recompute_amount_paid();
