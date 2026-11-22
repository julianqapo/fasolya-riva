-- fn_to_base(p_amount bigint, p_rate numeric, p_from_dec integer, p_to_dec integer) RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   Converts an amount in another currency (smallest unit) to the base currency
--            (smallest unit), in exact decimals, rounded half away from zero (MONEY MATH RULE,
--            ROUNDING RULE). The only place this math is written.
-- INPUTS:    p_amount    amount in the other currency's smallest unit
--            p_rate      base major units per 1 major unit of the other currency
--            p_from_dec  decimal places of the other currency
--            p_to_dec    decimal places of the base currency
-- OUTPUT:    the base amount, a whole number.
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none (pure math)
-- CALLED BY: every fill_base trigger, fn_product_finish_set_cost_base, the invoice triggers.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.fn_to_base(p_amount bigint, p_rate numeric, p_from_dec integer, p_to_dec integer)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount::numeric * p_rate
           * pg_catalog.power(10::numeric, (p_to_dec - p_from_dec)::numeric))::bigint
$$;
ALTER FUNCTION public.fn_to_base(bigint, numeric, integer, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_to_base(bigint, numeric, integer, integer) FROM PUBLIC;
