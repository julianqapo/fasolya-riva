-- 0318_online_debt_payment_both.sql
--
-- RUNS ON:  both
-- WHAT:     fn_take_online_debt_payment: a customer's online payment of their debt goes on that debt as one debt payment row
--           (card, no staff member, the note naming the provider and the try), or on none when less is still owed than it
--           paid. Used by finish_online_payment on the cloud (0319) and apply_online_debt_payment on the shop PC (0320).
-- WHY:      ONLINE PAYMENT GATEWAY RULE point 12 (owner, 2026-12-13): a customer pays a debt from the app. One function so
--           both modes save the same rows. Example: Ahmed pays the 20,000 he owes with ZainCash; his debt is 0.
-- SAFE:     one new internal function, never granted. Nothing else changes.
-- MATCHES:  sql/rpc/fn_take_online_debt_payment.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 12

-- rpc/fn_take_online_debt_payment.sql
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
