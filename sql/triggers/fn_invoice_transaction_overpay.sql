-- fn_invoice_transaction_overpay() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Two guards on supplier money, in the invoice's currency: a row that raises what is paid may
--           not pay more than is left (except a payment before any goods arrived, PAYING A SUPPLIER IN
--           ADVANCE); a row that lowers it may not take total paid below 0, and a refund or cancelled
--           payment may not take net money paid (excluding write_off, 0436) below 0. Reads a cancellation
--           row's values from its original (EFFECTIVE VALUES), so it never depends on trigger order.
-- KIND:     GUARD
-- ATTACHED: trg_invoice_transaction_overpay BEFORE INSERT ON invoice_transaction FOR EACH ROW (its name
--           sorts after _fill_base, which it reads)
-- TABLES:   invoice (lock), invoice_transaction, product_finish (read)
-- LOCKS:    the invoice row FOR UPDATE
-- ERRORS:   OVERPAY, REFUND_TOO_BIG.

CREATE FUNCTION public.fn_invoice_transaction_overpay()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  o public.invoice_transaction%ROWTYPE; v_type public.invoice_transaction_type; v_inv bigint; v_amt numeric;
  v_final numeric; v_paid numeric; v_money_paid numeric;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_inv := o.id_invoice; v_amt := -o.amount_in_invoice_currency;
  ELSE
    v_type := NEW.type; v_inv := NEW.id_invoice; v_amt := NEW.amount_in_invoice_currency;
  END IF;
  IF v_amt = 0 THEN RETURN NEW; END IF;
  SELECT final_total INTO v_final FROM public.invoice WHERE id_business = NEW.id_business AND id = v_inv FOR UPDATE;
  SELECT COALESCE(SUM(amount_in_invoice_currency), 0),
         COALESCE(SUM(amount_in_invoice_currency) FILTER (WHERE type IN ('payment', 'refund')), 0)
    INTO v_paid, v_money_paid
    FROM public.invoice_transaction
   WHERE id_business = NEW.id_business AND id_invoice = v_inv;
  IF v_amt > 0 THEN
    IF v_type = 'payment' AND NEW.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.product_finish WHERE id_business = NEW.id_business AND id_invoice = v_inv) THEN
      RETURN NEW;   -- PAYING A SUPPLIER IN ADVANCE
    END IF;
    IF v_amt > v_final - v_paid THEN
      PERFORM public.fn_raise('OVERPAY',
        pg_catalog.format('overpay: invoice final_total=%s, paid=%s, attempted=%s', v_final, v_paid, v_amt), 'invoice', v_inv);
    END IF;
  ELSE
    IF v_paid + v_amt < 0 THEN
      PERFORM public.fn_raise('REFUND_TOO_BIG', pg_catalog.format('invoice %s: paid would be %s, below zero', v_inv, v_paid + v_amt), 'invoice', v_inv);
    END IF;
    -- 0436: a supplier refund or cancelled payment may never exceed actual money paid on this invoice (write_off moved no money)
    IF v_type IN ('payment', 'refund') AND v_money_paid + v_amt < 0 THEN
      PERFORM public.fn_raise('REFUND_TOO_BIG',
        pg_catalog.format('invoice %s: money paid would be %s, below zero', v_inv, v_money_paid + v_amt), 'invoice', v_inv);
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_overpay() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_overpay() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_overpay BEFORE INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_invoice_transaction_overpay();
