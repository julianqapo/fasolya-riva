-- fn_check_quantity(p_quantity numeric, p_table text, p_id bigint) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   NUMBER LIMIT RULE (0144): a quantity a person sends has at most 3 decimals (every quantity column is
--            numeric(14,3)) and is below 100,000,000,000. Refused with its own code instead of a bare database error or a
--            quiet rounding. Why: 0.0004 rounded to 0.000 and was refused by a CHECK with no code ("Something went wrong"),
--            1.0006 was quietly sold as 1.001, and a quantity past the column's size failed with "numeric field overflow".
-- INPUTS:    the quantity, and the table and row named in the error
-- OUTPUT:    nothing
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    at most 3 decimals (QUANTITY_DECIMALS); below 100,000,000,000 (NUMBER_TOO_BIG). A missing, NaN, 0 or negative
--            quantity is the caller's own check (NEGATIVE_VALUE or INVALID_VALUE), so it passes here untouched.
-- CALLED BY: fn_place_order_line (send_order, approve_online_order), checkout_order, return_items, receive_stock, correct_batch,
--            fn_record_movement (record_damage, record_write_off, record_consumption, record_return_to_supplier)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    QUANTITY_DECIMALS, NUMBER_TOO_BIG

CREATE FUNCTION public.fn_check_quantity(p_quantity numeric, p_table text, p_id bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF p_quantity IS NULL OR p_quantity = 'NaN'::numeric OR p_quantity <= 0 THEN
    RETURN;
  END IF;
  IF p_quantity >= 100000000000 THEN
    PERFORM public.fn_raise('NUMBER_TOO_BIG', 'a quantity is at most 99,999,999,999.999', p_table, p_id);
  END IF;
  IF p_quantity <> pg_catalog.round(p_quantity, 3) THEN
    PERFORM public.fn_raise('QUANTITY_DECIMALS', pg_catalog.format('a quantity has at most 3 decimals, not %s', p_quantity), p_table, p_id);
  END IF;
END
$$;
ALTER FUNCTION public.fn_check_quantity(numeric, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_check_quantity(numeric, text, bigint) FROM PUBLIC;
