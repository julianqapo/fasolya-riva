-- fn_to_base(p_amount numeric, p_rate numeric) RETURNS numeric
--
-- RUNS ON:   both
-- PURPOSE:   Converts an amount in another currency to the base currency: the amount times the rate, rounded to 3 digits
--            after the point, half away from zero (MONEY MATH RULE, ROUNDING RULE). The only place this math is written.
--            Every amount is the number people type (MONEY IS A NUMBER RULE, 0244): 1.5 dollars is 1.5, so nothing is
--            scaled by a currency's decimal places any more.
-- INPUTS:    p_amount  the amount in the other currency
--            p_rate    base units per 1 unit of the other currency (1 USD = 1,310 IQD: 1310)
-- OUTPUT:    the base amount, at most 3 digits after the point. Example: 1.5 USD at 1,310 → 1,965 IQD.
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none (pure math)
-- CALLED BY: every fill_base trigger, fn_take_payment, fn_product_finish_set_cost_base, the invoice triggers, the recount.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.fn_to_base(p_amount numeric, p_rate numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount * p_rate, 3)
$$;
ALTER FUNCTION public.fn_to_base(numeric, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_to_base(numeric, numeric) FROM PUBLIC;
