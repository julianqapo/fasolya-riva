-- 0426_overpayment_online_local
--
-- RUNS ON: local
-- WHAT:    apply_online_payment and apply_online_debt_payment record late online payments (closed bill or already-paid
--          debt) directly onto local reservation_transaction as type = 'overpayment' (payment_method = 'card') and return
--          applied = true with id_reservation_transaction.
-- WHY:     Every reservation payment and refund stays on reservation_transaction, and returning an overpayment in hybrid
--          mode happens 100% locally via refund_overpayment (even offline) with no two-server cloud timeout race.
-- SAFE:    Replaces apply_online_payment and apply_online_debt_payment with unchanged signatures.
-- MATCHES: sql/rpc/apply_online_payment.sql; sql/rpc/apply_online_debt_payment.sql

-- rpc/apply_online_payment.sql
CREATE OR REPLACE FUNCTION public.apply_online_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_closed boolean; v_take jsonb; v_label text; v_res jsonb; v_tx bigint;
BEGIN
  IF p_id_online_payment IS NULL OR p_id_online_payment <= 0 OR p_id_reservation IS NULL OR p_id_currency IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the online payment, its bill and its currency', 'reservation', p_id_reservation);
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
  -- one key per cloud payment: taken twice, the second answer is the first
  v_key := pg_catalog.md5('customer_online_payment/' || p_id_online_payment::text)::uuid;
  v_prev := public.fn_request_key_begin(p_id_business, v_key, 'apply_online_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'p', p_provider));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- taken before, also after its key was deleted (2 days): the first answer again, nothing added (0344)
  SELECT result INTO v_prev FROM public.online_payment_taken
   WHERE id_business = p_id_business AND id_customer_online_payment = p_id_online_payment;
  IF FOUND THEN RETURN public.fn_request_key_finish(p_id_business, v_key, v_prev); END IF;

  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    v_res := pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_found');
  ELSIF v_closed THEN
    -- closed bill (0426): record the late online payment directly on reservation_transaction as 'overpayment' so staff
    -- see it on the reservation and return it locally via refund_overpayment without a cloud round-trip
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'overpayment', 'card', p_amount, 0, NULL,
      v_label || ' · online payment ' || p_id_online_payment::text)
    RETURNING id INTO v_tx;
    v_res := pg_catalog.jsonb_build_object('applied', true, 'id_reservation_transaction', v_tx);
  ELSE
    v_take := public.fn_take_payment(p_id_business, NULL, p_id_reservation, p_amount, p_id_currency, 'card', 0, NULL, 0, false,
      v_label || ' · online payment ' || p_id_online_payment::text, NULL);
    v_res := pg_catalog.jsonb_build_object('applied', true,
      'id_reservation_transaction', COALESCE((v_take ->> 'payment')::bigint, (v_take ->> 'tip')::bigint));
  END IF;
  INSERT INTO public.online_payment_taken (id_business, id_customer_online_payment, result)
  VALUES (p_id_business, p_id_online_payment, v_res);
  RETURN public.fn_request_key_finish(p_id_business, v_key, v_res);
END
$$;
ALTER FUNCTION public.apply_online_payment(bigint, bigint, bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_online_payment(bigint, bigint, bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_online_payment(bigint, bigint, bigint, numeric, bigint, text) TO fasolya_local_server;

-- rpc/apply_online_debt_payment.sql
CREATE OR REPLACE FUNCTION public.apply_online_debt_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint,
  p_id_business_customer bigint, p_amount numeric, p_id_currency bigint, p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_label text; v_tx bigint; v_res jsonb;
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
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
        amount, amount_in_base_currency, id_staff, note)
      VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'overpayment', 'card', p_amount, 0, NULL,
        v_label || ' · online payment ' || p_id_online_payment::text)
      RETURNING id INTO v_tx;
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
