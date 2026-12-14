-- 0320_online_debt_payment_local.sql
--
-- RUNS ON:  local
-- WHAT:     apply_online_debt_payment: a hybrid business's shop PC puts a customer's online payment of their debt, read from the
--           cloud (list_online_payments, 0319), on that debt here (fn_take_online_debt_payment, 0318), once per cloud payment;
--           not when less is still owed than it paid (then Corrections lists it for staff to give back).
-- WHY:      ONLINE PAYMENT GATEWAY RULE point 12: a hybrid business's debts live on its shop PC. Example: Ahmed pays the 20,000
--           he owes Riva with ZainCash; within 20 seconds her Customers page shows his debt at 0.
-- SAFE:     one new function, granted only to the shop PC program's role. Nothing else changes.
-- MATCHES:  sql/rpc/apply_online_debt_payment.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 12

-- rpc/apply_online_debt_payment.sql
CREATE FUNCTION public.apply_online_debt_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint,
  p_id_business_customer bigint, p_amount numeric, p_id_currency bigint, p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_label text; v_tx bigint;
BEGIN
  IF p_id_online_payment IS NULL OR p_id_online_payment <= 0 OR p_id_reservation IS NULL OR p_id_business_customer IS NULL
     OR p_id_currency IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the online payment, its bill, its customer and its currency', 'reservation', p_id_reservation);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'an online payment is above 0', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  v_label := CASE p_provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END;
  IF v_label IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'zaincash, fastpay or qicard', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- one key per cloud payment, the same as apply_online_payment's: a payment is a bill's or a debt's, never both
  v_key := pg_catalog.md5('customer_online_payment/' || p_id_online_payment::text)::uuid;
  v_prev := public.fn_request_key_begin(p_id_business, v_key, 'apply_online_debt_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'bc', p_id_business_customer, 'a', p_amount, 'c', p_id_currency, 'p', p_provider));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  v_tx := public.fn_take_online_debt_payment(p_id_business, p_id_reservation, p_id_business_customer, p_amount, p_id_currency,
    v_label || ' · online payment ' || p_id_online_payment::text);
  RETURN public.fn_request_key_finish(p_id_business, v_key, CASE WHEN v_tx IS NULL
    THEN pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_owed')
    ELSE pg_catalog.jsonb_build_object('applied', true, 'id_reservation_transaction', v_tx) END);
END
$$;
ALTER FUNCTION public.apply_online_debt_payment(bigint, bigint, bigint, bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_online_debt_payment(bigint, bigint, bigint, bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_online_debt_payment(bigint, bigint, bigint, bigint, numeric, bigint, text) TO fasolya_local_server;
