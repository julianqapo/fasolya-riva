-- fn_take_online_debt_payment(p_id_business bigint, p_id_reservation bigint, p_id_business_customer bigint, p_amount numeric,
--   p_id_currency bigint, p_note text) RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 12 (owner, 2026-12-13): a customer's online payment of their debt goes on that
--            debt: one 'debt_payment' row on the bill the debt is on, a card payment with no staff member, its note naming the
--            provider and the try ("ZainCash · online payment 812"), so business_customer.debt goes down (its trigger) and the
--            closed bill still balances (a debt payment is not in the bill's paid). The one place both modes write it:
--            finish_online_payment on a cloud business, apply_online_debt_payment on a hybrid business's shop PC.
--            All or nothing: a payment bigger than what is still owed on that debt (the cashier took cash for it meanwhile)
--            returns NULL here, and the caller records it on the debt's reservation as type = 'overpayment' (0425, 0426, 0428,
--            0429) so staff see it on Corrections (list_overpaid_bills) and return it via refund_overpayment.
--            Example: Ahmed owes 20,000 on Saturday's bill; he pays 20,000 with ZainCash; a debt payment of 20,000 is saved and
--            his debt is 0. Had the cashier taken his 20,000 in cash a minute before, this returns NULL and the caller records an overpayment.
-- INPUTS:    the business; the bill the debt is on; the business customer who owes it; the amount and its currency (the try's,
--            read by the caller from the cloud's payment, never from a phone); the note
-- OUTPUT:    the new debt payment row, or NULL: the bill or the customer is not here, or less than the amount is still owed
-- TABLES:    reservation, business_customer (lock), reservation_transaction (read, insert), currency, exchange_rate (read: the rate)
-- LOCKS:     the bill, then the customer, FOR UPDATE (the order every debt writer keeps, record_debt_payment)
-- CHECKS:    the bill and the customer in this business; the amount, in the base currency, at most what is still owed on the
--            debt (fn_bill_open_debt; the table's own trigger, trg_reservation_transaction_overpay_debt, holds it too)
-- CALLED BY: finish_online_payment (cloud), apply_online_debt_payment (local)
-- ACCESS:    internal, never granted. SECURITY DEFINER, SET search_path = ''. No Log row: the customer paid, not staff, and the
--            online payment is the record (as an online payment on a bill).
-- ERRORS:    those of the row's own triggers (none expected: the debt is checked first)

CREATE FUNCTION public.fn_take_online_debt_payment(p_id_business bigint, p_id_reservation bigint, p_id_business_customer bigint,
  p_amount numeric, p_id_currency bigint, p_note text)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id bigint;
BEGIN
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = p_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF public.fn_to_base(p_amount, public.fn_current_rate(p_id_business, p_id_currency))
     > public.fn_bill_open_debt(p_id_business, p_id_reservation, p_id_business_customer) THEN
    RETURN NULL;
  END IF;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_business_customer, id_staff, note)
  VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'debt_payment', 'card', p_amount, 0, p_id_business_customer, NULL, p_note)
  RETURNING id INTO v_id;
  RETURN v_id;
END
$$;
ALTER FUNCTION public.fn_take_online_debt_payment(bigint, bigint, bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_take_online_debt_payment(bigint, bigint, bigint, numeric, bigint, text) FROM PUBLIC;
