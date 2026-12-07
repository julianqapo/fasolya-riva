-- fn_from_base(p_amount_base numeric, p_rate numeric) RETURNS numeric
--
-- RUNS ON:   both
-- PURPOSE:   Converts a base amount to another currency at that currency's rate: the amount divided by the rate, rounded
--            to 3 digits after the point, half away from zero (MONEY MATH RULE, MONEY IS A NUMBER RULE).
-- INPUTS:    p_amount_base  the amount in the base currency
--            p_rate         base units per 1 unit of the other currency
-- OUTPUT:    the amount in the other currency. Example: 1,965 IQD at 1,310 → 1.5 USD.
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: trg_invoice_transaction_fill_base (what a payment settles in the invoice's currency).
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    division by zero only if a rate were 0, which every rate CHECK refuses.

CREATE FUNCTION public.fn_from_base(p_amount_base numeric, p_rate numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount_base / p_rate, 3)
$$;
ALTER FUNCTION public.fn_from_base(numeric, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_from_base(numeric, numeric) FROM PUBLIC;
