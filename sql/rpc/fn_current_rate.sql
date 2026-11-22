-- fn_current_rate(p_id_business bigint, p_id_currency bigint) RETURNS numeric
--
-- RUNS ON:   both
-- PURPOSE:   The ONLY place a rate is looked up (EXCHANGE RATE RULE): 1 for the base currency,
--            otherwise the owner's rate of that currency to the base. The app never sends a rate.
-- INPUTS:    p_id_business, p_id_currency
-- OUTPUT:    base major units per 1 major unit of p_id_currency.
-- TABLES:    currency (read), exchange_rate (read FOR SHARE)
-- LOCKS:     the exchange_rate row FOR SHARE (a rate change at the same second waits for this payment).
-- CHECKS:    the currency is in this business (NOT_FOUND); a rate is set (RATE_MISSING).
-- CALLED BY: every fill_base trigger, create_invoice, trg_invoice_transaction_fill_base.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    NOT_FOUND, RATE_MISSING.

CREATE FUNCTION public.fn_current_rate(p_id_business bigint, p_id_currency bigint)
RETURNS numeric
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_is_base boolean;
  v_base    bigint;
  v_rate    numeric;
BEGIN
  SELECT is_base INTO v_is_base FROM public.currency WHERE id_business = p_id_business AND id = p_id_currency;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s.%s not found', p_id_business, p_id_currency), 'currency', p_id_currency);
  END IF;
  IF v_is_base THEN
    RETURN 1;
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  SELECT rate INTO v_rate FROM public.exchange_rate
   WHERE id_business = p_id_business AND id_currency_from = p_id_currency AND id_currency_to = v_base
   FOR SHARE;
  IF v_rate IS NULL THEN
    PERFORM public.fn_raise('RATE_MISSING', pg_catalog.format('no exchange rate set for currency %s', p_id_currency), 'currency', p_id_currency);
  END IF;
  RETURN v_rate;
END
$$;
ALTER FUNCTION public.fn_current_rate(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_current_rate(bigint, bigint) FROM PUBLIC;
