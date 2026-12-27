-- apply_online_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint, p_amount numeric,
--   p_id_currency bigint, p_provider text) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 7 (0301): a customer's online payment, confirmed by the provider on the cloud,
--            goes on a hybrid business's bill on its shop PC: a card payment with no staff member, as finish_online_payment
--            does on a cloud business (the same fn_take_payment call, so both modes save the same rows). The note names the
--            provider and the cloud's payment ("ZainCash · online payment 812"), so staff and the receipt say where it came
--            from.
--            Once only: a key made from the cloud's payment id goes through the REQUEST KEY RULE, so the same payment taken
--            again (the shop PC put it on the bill, then lost the internet before telling the cloud) returns the first answer
--            and adds nothing. Example: Sara's 18,000 is put on table 4; the internet drops before the cloud is told; at the
--            next look the cloud lists it again, and the bill still shows one 18,000.
--            And for good (0344): the key is deleted after 2 days, so each payment taken is also kept in online_payment_taken,
--            never deleted, with its answer. Example: the internet stays down 3 days after Sara's 18,000 went on the bill; the
--            cloud lists it again, and the bill still shows one 18,000.
--            When the bill is already closed (0426), it is recorded directly on reservation_transaction as type = 'overpayment'
--            (payment_method = 'card') so staff see it on Corrections (list_overpaid_bills) and return it locally via
--            refund_overpayment. If the bill is not found locally, returns applied = false.
-- INPUTS:    the business (the shop PC's own); the cloud's payment, its bill, amount, currency and provider (all read from the
--            cloud by the program, never sent by a tablet)
-- OUTPUT:    {"applied": true, "id_reservation_transaction"} or {"applied": false, "reason": "not_found"}
-- TABLES:    reservation (lock), currency (read), reservation_transaction (insert, through fn_take_payment), request_key,
--            online_payment_taken (read, insert)
-- LOCKS:     the business lock (fn_block_on_lockdown) → the request key's row (two takes of one payment wait here, so the
--            online_payment_taken read after it is never stale) → the bill FOR UPDATE (LOCK BEFORE READ)
-- CHECKS:    every input given, ids and the amount above 0 and within the number limit (INVALID_VALUE, NEGATIVE_VALUE,
--            NUMBER_TOO_BIG); a known provider (INVALID_VALUE); the bill in this business (open bills take a payment; closed
--            bills record type = 'overpayment', 0426; missing bills return applied = false); the currency active in this
--            business (NOT_FOUND, fn_take_payment)
-- CALLED BY: the local server program (shop-pc/server/src/cloud/online-payments.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins: it takes the business and the amount
--            as inputs. SET search_path = ''. No Log row: the customer paid, not staff, and the payment row is the record
--            (as finish_online_payment on the cloud).
-- ERRORS:    INVALID_VALUE, NEGATIVE_VALUE, NUMBER_TOO_BIG, AMOUNT_DECIMALS, NOT_FOUND, REQUEST_KEY_REUSED; those of
--            fn_block_on_lockdown

CREATE FUNCTION public.apply_online_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint, p_amount numeric,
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
