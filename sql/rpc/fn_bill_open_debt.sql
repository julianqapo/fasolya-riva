-- fn_bill_open_debt(p_id_business bigint, p_id_reservation bigint, p_id_business_customer bigint)
--   RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   What a customer still owes on ONE bill (BILL DEBT RULE): its 'debt' rows minus its
--            'debt_payment' and 'debt_write_off' rows for that customer, cancellations included,
--            base currency. The one place this number is written.
-- INPUTS:    the business, the bill, the business_customer
-- OUTPUT:    the open debt, 0 when there is none.
-- TABLES:    reservation_transaction (read)
-- LOCKS:     none itself: every caller locks the bill, then the customer, before calling it.
-- CHECKS:    none
-- CALLED BY: trg_reservation_transaction_fill_base (debt cap), the debt overpay trigger,
--            record_debt_payment, write_off_debt, the MONEY BACK steps.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.fn_bill_open_debt(p_id_business bigint, p_id_reservation bigint, p_id_business_customer bigint)
RETURNS bigint
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency
                           ELSE -amount_in_base_currency END), 0)::bigint
    FROM public.reservation_transaction
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation
     AND id_business_customer = p_id_business_customer
     AND type IN ('debt', 'debt_payment', 'debt_write_off')
$$;
ALTER FUNCTION public.fn_bill_open_debt(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_open_debt(bigint, bigint, bigint) FROM PUBLIC;
