-- record_online_payment_given_back(p_id_business bigint, p_id_staff bigint, p_id_online_payment bigint, p_amount numeric,
--   p_id_currency bigint, p_provider text, p_from_drawer boolean) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 10, hybrid (0304): the shop PC's half of Given back on a hybrid business. A
--            tablet's give_back_online_payment reaches the shop PC, which records here, on the business's own database, what
--            happened at the counter: the drawer's take-out when the money was given in cash, and the Log row naming who gave it
--            back, saved only once the cloud marked the payment (0340: the payment is the cloud's). The program runs this
--            call and holds it, not saved, while it asks the cloud (give_back_online_payment_server): saved when the cloud
--            said yes, undone when it refused or could not be reached; a drawer without the cash refuses it
--            (INSUFFICIENT_FUNDS) before the cloud marks anything. Why held (owner, 2026-12-19; before: tried, undone, and
--            run again after the cloud's yes): another tablet could take the drawer's cash while the cloud was asked, so
--            the cloud said "given back" and this was refused, with nothing recorded. Held, this keeps the business lock,
--            so that tablet's save waits. When the cloud's answer was lost, the next tap runs this after the cloud's answer.
--            Once only: a key made from the cloud's payment id goes through the REQUEST KEY RULE, so a tap tried again (the
--            answer to the tablet was lost after this was saved) takes nothing from the drawer a second time. Example: the
--            cashier gives Sara 18,000 from the drawer; the cloud marked it and this recorded it; the tablet's answer was lost;
--            the next tap changes nothing, and the drawer still shows one 18,000 out.
-- INPUTS:    the business (the shop PC's own); the staff member the shop PC checked; the cloud's payment, its amount, currency
--            and provider (all read from the cloud by the program, never sent by a tablet); whether from the drawer (the tap's)
-- OUTPUT:    {"from_drawer", "id_add_take_money"} (the drawer's row, or null)
-- TABLES:    staff (read), add_take_money (insert), log, request_key
-- LOCKS:     the business lock (fn_block_on_lockdown) → the request key's row
-- CHECKS:    every input given, ids and the amount above 0 and within the number limit (INVALID_VALUE, NEGATIVE_VALUE,
--            NUMBER_TOO_BIG); a known provider (INVALID_VALUE); the staff member in this business (NOT_FOUND) and active
--            (STAFF_INACTIVE); the drawer never below 0 (INSUFFICIENT_FUNDS, by trigger)
-- CALLED BY: the local server program (shop-pc/server/src/cloud/online-payments.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins: it takes the business, the staff member
--            and the amount as inputs. SET search_path = ''.
-- ERRORS:    INVALID_VALUE, NEGATIVE_VALUE, NUMBER_TOO_BIG, AMOUNT_DECIMALS, NOT_FOUND, STAFF_INACTIVE, INSUFFICIENT_FUNDS,
--            RATE_MISSING, REQUEST_KEY_REUSED; those of fn_block_on_lockdown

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
