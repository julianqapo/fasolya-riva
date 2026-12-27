-- 0429_debt_overpayment_customer_check_local
--
-- RUNS ON: local
-- WHAT:    apply_online_debt_payment verifies business_customer exists before falling back to an 'overpayment' row on a
--          paid-off debt, and includes the customer's name in the overpayment note.
-- WHY:     Ensures a missing business_customer returns applied = false instead of writing a stray overpayment row, and
--          lets staff immediately see whose debt was paid twice in Corrections (matching 0321).
-- SAFE:    Replaces apply_online_debt_payment with unchanged signature.
-- MATCHES: sql/rpc/apply_online_debt_payment.sql

-- rpc/apply_online_debt_payment.sql
CREATE OR REPLACE FUNCTION public.apply_online_debt_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint,
  p_id_business_customer bigint, p_amount numeric, p_id_currency bigint, p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_label text; v_tx bigint; v_res jsonb; v_cname text;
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
  -- taken before, also after its key was deleted (2 days): the first answer again, nothing added (0344)
  SELECT result INTO v_prev FROM public.online_payment_taken
   WHERE id_business = p_id_business AND id_customer_online_payment = p_id_online_payment;
  IF FOUND THEN RETURN public.fn_request_key_finish(p_id_business, v_key, v_prev); END IF;
  v_tx := public.fn_take_online_debt_payment(p_id_business, p_id_reservation, p_id_business_customer, p_amount, p_id_currency,
    v_label || ' · online payment ' || p_id_online_payment::text);
  IF v_tx IS NULL THEN
    -- debt already paid (0426): record the late online payment directly on the debt's reservation as 'overpayment'
    PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
    IF FOUND THEN
      SELECT name INTO v_cname FROM public.business_customer WHERE id_business = p_id_business AND id = p_id_business_customer;
      IF FOUND THEN
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
          amount, amount_in_base_currency, id_staff, note)
        VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'overpayment', 'card', p_amount, 0, NULL,
          v_label || ' · online payment ' || p_id_online_payment::text || COALESCE(' · ' || v_cname, ''))
        RETURNING id INTO v_tx;
      END IF;
    END IF;
  END IF;
  v_res := CASE WHEN v_tx IS NULL
    THEN pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_owed')
    ELSE pg_catalog.jsonb_build_object('applied', true, 'id_reservation_transaction', v_tx) END;
  INSERT INTO public.online_payment_taken (id_business, id_customer_online_payment, result)
  VALUES (p_id_business, p_id_online_payment, v_res);
  RETURN public.fn_request_key_finish(p_id_business, v_key, v_res);
END
$$;
ALTER FUNCTION public.apply_online_debt_payment(bigint, bigint, bigint, bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_online_debt_payment(bigint, bigint, bigint, bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_online_debt_payment(bigint, bigint, bigint, bigint, numeric, bigint, text) TO fasolya_local_server;
