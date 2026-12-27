-- apply_online_debt_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint,
--   p_id_business_customer bigint, p_amount numeric, p_id_currency bigint, p_provider text) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 12 (0320): a customer's online payment of their debt, confirmed by the provider on
--            the cloud, goes on that debt on a hybrid business's shop PC: one debt payment row (fn_take_online_debt_payment, the
--            same rows finish_online_payment saves on a cloud business). Example: Ahmed pays the 20,000 he owes on Saturday's
--            bill with ZainCash; within 20 seconds Riva's Customers page shows his debt at 0.
--            Once only: a key made from the cloud's payment id (REQUEST KEY RULE), so the same payment taken again (the
--            internet dropped before the cloud was told) adds nothing. And for good (0344, audit #7): the key is deleted after
--            2 days, so each payment taken is also kept in online_payment_taken, never deleted. Example: Ahmed's 10,000 comes
--            off his 30,000 debt and the internet drops for 3 days; the cloud lists it again, and his debt stays 20,000.
--            When less is still owed than it paid (the cashier took cash meanwhile), it is recorded directly on the debt's
--            reservation as reservation_transaction.type = 'overpayment' (0426, 0429) so staff return it locally via
--            refund_overpayment (list_overpaid_bills). Returns applied = false only if the bill or customer is not here.
-- INPUTS:    the business (the shop PC's own); the cloud's payment, its bill, the business customer whose debt it pays, the
--            amount, currency and provider (all read from the cloud by the program, never sent by a tablet)
-- OUTPUT:    {"applied": true, "id_reservation_transaction"} or {"applied": false, "reason": "not_owed"}
-- TABLES:    reservation, business_customer (lock), reservation_transaction (read, insert, through
--            fn_take_online_debt_payment), currency, exchange_rate (read), request_key, online_payment_taken (read, insert)
-- LOCKS:     the business lock (fn_block_on_lockdown) → the request key's row (two takes of one payment wait here, so the
--            online_payment_taken read after it is never stale) → the bill → the customer FOR UPDATE
-- CHECKS:    every input given, ids and the amount above 0 and within the number limit (INVALID_VALUE, NEGATIVE_VALUE,
--            NUMBER_TOO_BIG); a known provider (INVALID_VALUE); the bill and the customer in this business (if less than the
--            amount is still owed, records type = 'overpayment' on the debt's reservation, 0426, 0429)
-- CALLED BY: the local server program (shop-pc/server/src/cloud/online-payments.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins: it takes the business and the amount as
--            inputs. SET search_path = ''. No Log row: the customer paid, not staff (as apply_online_payment).
-- ERRORS:    INVALID_VALUE, NEGATIVE_VALUE, NUMBER_TOO_BIG, AMOUNT_DECIMALS, REQUEST_KEY_REUSED; those of fn_block_on_lockdown

CREATE FUNCTION public.apply_online_debt_payment(p_id_business bigint, p_id_online_payment bigint, p_id_reservation bigint,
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
