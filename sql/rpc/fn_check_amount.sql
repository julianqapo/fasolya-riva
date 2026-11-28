-- fn_check_amount(p_amount numeric, p_table text, p_id bigint) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   NUMBER LIMIT RULE (0144): a money amount, typed or worked out (a payment, a price, a cost, a line's price times
--            its quantity, a batch's cost of one), is at most 1,000,000,000,000,000 in its currency's smallest unit, plus or
--            minus. Refused with its own code instead of a bare "bigint out of range". Why: a slip of the finger with many
--            zeros was either saved as a real payment of that size or failed deep in a total with no code; the limit is
--            far above any real bill (a million billion dinars) and keeps every total of the business far inside bigint.
-- INPUTS:    the amount (numeric, so a value already past bigint is caught before it is cast), and the table and row
--            named in the error
-- OUTPUT:    nothing
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    -10^15 to 10^15 (NUMBER_TOO_BIG). A missing amount is the caller's own check.
-- CALLED BY: fn_take_payment, set_product_price, set_product_prep_cost, set_discount, receive_stock, correct_batch,
--            fn_place_order_line; the triggers fn_reservation_transaction_fill_base, fn_invoice_transaction_fill_base,
--            fn_expenditure_fill_base, fn_add_take_money_fill_base and fn_product_finish_set_cost_base
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    NUMBER_TOO_BIG

CREATE FUNCTION public.fn_check_amount(p_amount numeric, p_table text, p_id bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF p_amount IS NOT NULL AND pg_catalog.abs(p_amount) > 1000000000000000 THEN
    PERFORM public.fn_raise('NUMBER_TOO_BIG', 'an amount is at most 1,000,000,000,000,000 in its smallest unit', p_table, p_id);
  END IF;
END
$$;
ALTER FUNCTION public.fn_check_amount(numeric, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_check_amount(numeric, text, bigint) FROM PUBLIC;
