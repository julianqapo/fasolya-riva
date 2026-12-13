-- 0301_online_payments_shop_pc_local
--
-- RUNS ON: local
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 7, the shop PC's part: apply_online_payment puts a customer's online payment,
--          read from the cloud (list_online_payments, 0300), on the bill here as a card payment with no staff member, once
--          per cloud payment (a request key made from its id), not on a bill that is closed or not here.
-- WHY:     A hybrid business's bill lives on its shop PC; without this the cashier never saw a payment made online. Example:
--          Sara pays 18,000 IQD with ZainCash at Riva's table 4; the cashier's tablet now shows it paid.
-- SAFE:    One new function, granted only to the shop PC program's role. Nothing else changes.
-- MATCHES: sql/rpc/apply_online_payment.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE

-- rpc/apply_online_payment.sql
CREATE FUNCTION public.apply_online_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_closed boolean; v_take jsonb; v_label text;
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

  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    RETURN public.fn_request_key_finish(p_id_business, v_key, pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_found'));
  END IF;
  IF v_closed THEN
    RETURN public.fn_request_key_finish(p_id_business, v_key, pg_catalog.jsonb_build_object('applied', false, 'reason', 'closed'));
  END IF;
  v_take := public.fn_take_payment(p_id_business, NULL, p_id_reservation, p_amount, p_id_currency, 'card', 0, NULL, 0, false,
    v_label || ' · online payment ' || p_id_online_payment::text, NULL);
  RETURN public.fn_request_key_finish(p_id_business, v_key, pg_catalog.jsonb_build_object('applied', true,
    'id_reservation_transaction', COALESCE((v_take ->> 'payment')::bigint, (v_take ->> 'tip')::bigint)));
END
$$;
ALTER FUNCTION public.apply_online_payment(bigint, bigint, bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_online_payment(bigint, bigint, bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_online_payment(bigint, bigint, bigint, numeric, bigint, text) TO fasolya_local_server;
