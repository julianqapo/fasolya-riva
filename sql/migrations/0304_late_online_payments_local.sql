-- 0304_late_online_payments_local
--
-- RUNS ON: local
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 10, the shop PC's part: record_online_payment_given_back records on a hybrid
--          business's own database what Given back did at the counter (the drawer's take-out when given in cash, and the Log
--          row naming who gave it back), once per cloud payment, before the shop PC marks the payment on the cloud (0303).
-- WHY:     A hybrid business's drawer and Log live on its shop PC; the cloud's copy is read-only. Example: the cashier gives
--          Sara 18,000 from Riva's drawer for a ZainCash payment that came after table 4 closed; the night's count now
--          expects 18,000 less.
-- SAFE:    One new function, granted only to the shop PC program's role. Nothing else changes.
-- MATCHES: sql/rpc/record_online_payment_given_back.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE

-- rpc/record_online_payment_given_back.sql
CREATE FUNCTION public.record_online_payment_given_back(p_id_business bigint, p_id_staff bigint, p_id_online_payment bigint,
  p_amount numeric, p_id_currency bigint, p_provider text, p_from_drawer boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_key uuid; v_prev jsonb; v_label text; v_active boolean; v_cash bigint;
BEGIN
  IF p_id_online_payment IS NULL OR p_id_online_payment <= 0 OR p_id_staff IS NULL OR p_id_currency IS NULL OR p_from_drawer IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the online payment, the staff member, the currency and whether from the drawer',
      'customer_online_payment', p_id_online_payment);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'an online payment is above 0', 'customer_online_payment', p_id_online_payment);
  END IF;
  PERFORM public.fn_check_amount(p_amount, 'customer_online_payment', p_id_online_payment);
  v_label := CASE p_provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END;
  IF v_label IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'zaincash, fastpay or qicard', 'customer_online_payment', p_id_online_payment);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT is_active INTO v_active FROM public.staff WHERE id_business = p_id_business AND id = p_id_staff AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such staff member', 'staff', p_id_staff); END IF;
  IF NOT v_active THEN PERFORM public.fn_raise('STAFF_INACTIVE', 'this staff member is switched off', 'staff', p_id_staff); END IF;
  -- one key per cloud payment: tried again, the second answer is the first, whatever was chosen the second time
  v_key := pg_catalog.md5('customer_online_payment/given_back/' || p_id_online_payment::text)::uuid;
  v_prev := public.fn_request_key_begin(p_id_business, v_key, 'record_online_payment_given_back', pg_catalog.jsonb_build_object(
    'a', p_amount, 'c', p_id_currency, 'p', p_provider));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_from_drawer THEN
    INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, note)
    VALUES (p_id_business, p_id_currency, 1, p_id_staff, -p_amount, 0, v_label || ' · online payment ' || p_id_online_payment || ' given back')
    RETURNING id INTO v_cash;
    PERFORM public.fn_log(p_id_business, 'add_take_money', v_cash, 'insert', pg_catalog.jsonb_build_object(
      'amount', -p_amount, 'id_currency', p_id_currency, 'id_online_payment', p_id_online_payment), p_id_staff, NULL);
  END IF;
  PERFORM public.fn_log(p_id_business, 'customer_online_payment', p_id_online_payment, 'update', pg_catalog.jsonb_build_object(
    'status', 'refunded', 'from_drawer', p_from_drawer, 'amount', p_amount, 'id_currency', p_id_currency), p_id_staff, NULL);
  RETURN public.fn_request_key_finish(p_id_business, v_key, pg_catalog.jsonb_build_object('from_drawer', p_from_drawer, 'id_add_take_money', v_cash));
END
$$;
ALTER FUNCTION public.record_online_payment_given_back(bigint, bigint, bigint, numeric, bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_online_payment_given_back(bigint, bigint, bigint, numeric, bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_online_payment_given_back(bigint, bigint, bigint, numeric, bigint, text, boolean) TO fasolya_local_server;
