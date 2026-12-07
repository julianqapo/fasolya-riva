-- discount_applied(p_total numeric, p_type public.discount_type, p_value numeric) RETURNS numeric
--
-- RUNS ON:   both
-- PURPOSE:   A total after its one discount (DISCOUNT CALCULATION): no discount → total; amount →
--            total − value, never below 0; percent → total − ROUND(total × value / 100, 3) (3 digits after the point,
--            MONEY IS A NUMBER RULE).
-- INPUTS:    p_total  in the row's own currency; p_type and p_value of the discount, or NULL
-- OUTPUT:    the final total.
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: fn_reservation_apply_line, fn_reservation_recompute_discount,
--            fn_invoice_recompute_final_total, the nightly recount.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.discount_applied(p_total numeric, p_type public.discount_type, p_value numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_type IS NULL THEN p_total
    WHEN p_type = 'amount' THEN GREATEST(0, p_total - p_value)
    ELSE p_total - pg_catalog.round(p_total * p_value / 100, 3)
  END
$$;
ALTER FUNCTION public.discount_applied(numeric, public.discount_type, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.discount_applied(numeric, public.discount_type, numeric) FROM PUBLIC;
