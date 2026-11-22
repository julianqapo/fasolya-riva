-- fn_from_base(p_amount_base bigint, p_rate numeric, p_base_dec integer, p_to_dec integer) RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   Converts a base amount to another currency at that currency's rate, exact decimals,
--            rounded half away from zero (MONEY MATH RULE).
-- INPUTS:    p_amount_base  base smallest units
--            p_rate         base major units per 1 major unit of the other currency
--            p_base_dec     decimal places of the base currency
--            p_to_dec       decimal places of the other currency
-- OUTPUT:    the amount in the other currency's smallest unit.
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: trg_invoice_transaction_fill_base (what a payment settles in the invoice's currency).
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    division by zero only if a rate were 0, which every rate CHECK refuses.

CREATE FUNCTION public.fn_from_base(p_amount_base bigint, p_rate numeric, p_base_dec integer, p_to_dec integer)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount_base::numeric / p_rate
           * pg_catalog.power(10::numeric, (p_to_dec - p_base_dec)::numeric))::bigint
$$;
ALTER FUNCTION public.fn_from_base(bigint, numeric, integer, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_from_base(bigint, numeric, integer, integer) FROM PUBLIC;
