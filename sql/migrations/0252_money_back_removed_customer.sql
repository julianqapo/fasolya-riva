-- 0252_money_back_removed_customer
--
-- RUNS ON: both
-- WHAT:    fn_money_back refuses its step 3 (off what was forgiven of the bill's debt) with CUSTOMER_REMOVED when that
--          customer was removed, instead of a raw error. It reaches refund_bill, return_items and correct_transaction.
-- WHY:     Step 3's negative debt_write_off raises the customer's debt for a moment before its negative debt lowers it,
--          and a removed customer may never owe (business_customer_removed_no_debt_check), so the table refused it and
--          the screen said "Something went wrong". Example: Ahmed's 30,000 on bill 12 is forgiven and Ahmed is removed;
--          a refund of 10,000 on bill 12 now says "This customer was removed" (CLEAR ERRORS).
-- SAFE:    Only the function changes, same inputs and output; what was refused before is still refused, now with its code.
-- MATCHES: sql/rpc/fn_money_back.sql; sql/RULES.md ERROR LAYERS RULE (CUSTOMER_REMOVED)

-- rpc/fn_money_back.sql
CREATE OR REPLACE FUNCTION public.fn_money_back(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
  p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_rest numeric := COALESCE(p_amount, 0); v_base bigint; v_cust bigint; v_take numeric; v_open numeric; v_owes numeric;
  v_removed boolean; r1 numeric := 0; r2 numeric := 0; r3 numeric := 0;
BEGIN
  IF v_rest <= 0 THEN RETURN pg_catalog.jsonb_build_object('debt', 0, 'write_off', 0, 'forgiven', 0, 'refund', 0); END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  SELECT id_business_customer INTO v_cust FROM public.reservation_transaction
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'debt'
   GROUP BY id_business_customer HAVING SUM(amount_in_base_currency) > 0 ORDER BY MIN(id) LIMIT 1;
  IF v_cust IS NOT NULL THEN
    SELECT debt, is_deleted INTO v_owes, v_removed FROM public.business_customer WHERE id_business = p_id_business AND id = v_cust FOR UPDATE;
    v_open := public.fn_bill_open_debt(p_id_business, p_id_reservation, v_cust);
    v_take := LEAST(v_rest, v_open, v_owes);
    IF v_take > 0 THEN
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, v_cust, p_id_staff, p_note);
      r1 := v_take; v_rest := v_rest - v_take;
    END IF;
  END IF;
  v_take := LEAST(v_rest, COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction
                                     WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'write_off'), 0));
  IF v_take > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_base, 1, 'write_off', -v_take, 0, p_id_staff, p_note);
    r2 := v_take; v_rest := v_rest - v_take;
  END IF;
  IF v_cust IS NOT NULL AND v_rest > 0 THEN
    v_take := LEAST(v_rest,
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = v_cust AND type = 'debt_write_off'), 0),
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = v_cust AND type = 'debt'), 0));
    IF v_take > 0 THEN
      -- DEBT RULE: the negative debt_write_off below raises their debt before the negative debt lowers it, and a removed
      -- customer may never owe (business_customer_removed_no_debt_check); say why instead of a raw error (CLEAR ERRORS, 0252)
      IF v_removed THEN
        PERFORM public.fn_raise('CUSTOMER_REMOVED', 'this customer was removed: their debt can no longer change', 'reservation', p_id_reservation);
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt_write_off', -v_take, 0, v_cust, p_id_staff, p_note);
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, v_cust, p_id_staff, p_note);
      r3 := v_take; v_rest := v_rest - v_take;
    END IF;
  END IF;
  IF v_rest > 0 THEN
    IF p_refund_way IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'choose how the money goes back', 'reservation', p_id_reservation); END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_base, 1, 'refund', p_refund_way, -v_rest, 0, p_id_staff, p_note);
  END IF;
  RETURN pg_catalog.jsonb_build_object('debt', r1, 'write_off', r2, 'forgiven', r3, 'refund', v_rest);
END
$$;
ALTER FUNCTION public.fn_money_back(bigint, bigint, bigint, numeric, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_money_back(bigint, bigint, bigint, numeric, public.payment_method, text) FROM PUBLIC;
