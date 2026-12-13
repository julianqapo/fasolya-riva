-- give_back_online_payment(p_request_key uuid, p_id_online_payment bigint, p_from_drawer boolean) RETURNS jsonb   [K]
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 10 (0303): Given back, on the Corrections page, for an online payment that came
--            after its bill was closed (list_late_online_payments): the payment is marked given back, and when staff gave the
--            money in cash (owner, 2026-12-13: "ask how") the drawer goes down by it, so the night's count is right; given back
--            through ZainCash's, FastPay's or Qi Card's own app, nothing leaves the drawer.
--            Example: Sara paid 18,000 IQD with ZainCash after the cashier closed table 4 with cash; the cashier hands her
--            18,000 from the drawer and taps Given back, In cash: the drawer shows 18,000 less, and Sara's payment says Refunded.
--            A hybrid shop PC answers its tablets itself (shop-pc/server/src/cloud/online-payments.ts): the drawer and the Log
--            are on the shop PC (record_online_payment_given_back), the mark on the cloud (give_back_online_payment_server).
-- INPUTS:    p_request_key; the payment; whether the money came out of the drawer
-- OUTPUT:    {"id", "id_add_take_money"} (the drawer's row, or null)
-- TABLES:    business (read), customer_online_payment (through fn_give_back_online_payment), add_take_money (insert), log,
--            request_key
-- LOCKS:     the business lock and the staff row (fn_staff_login) → the request key → the payment FOR UPDATE
-- CHECKS:    permission 'corrections'; not a hybrid business, whose shop PC answers (HYBRID_READ_ONLY); the payment and whether
--            from the drawer given (INVALID_VALUE); those of fn_give_back_online_payment; the drawer never below 0
--            (INSUFFICIENT_FUNDS, by trigger)
-- RECORD:    the payment's status; the drawer's take-out, noted "ZainCash · online payment 812 given back"; a Log row for each
-- CALLED BY: the staff app's Corrections page, on the cloud
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, HYBRID_READ_ONLY, INVALID_VALUE, NOT_FOUND, PAYMENT_ALREADY_GIVEN_BACK,
--            PAYMENT_NOT_LATE, INSUFFICIENT_FUNDS, RATE_MISSING, REQUEST_KEY_*

CREATE FUNCTION public.give_back_online_payment(p_request_key uuid, p_id_online_payment bigint, p_from_drawer boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; p jsonb; v_cash bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) = 'hybrid' THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY', 'a business on its shop PC gives it back there', 'customer_online_payment', p_id_online_payment);
  END IF;
  IF p_id_online_payment IS NULL OR p_from_drawer IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which payment, and whether the money came out of the drawer', 'customer_online_payment', p_id_online_payment);
  END IF;
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'give_back_online_payment',
    pg_catalog.jsonb_build_object('p', p_id_online_payment, 'd', p_from_drawer));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  p := public.fn_give_back_online_payment(l.o_id_business, p_id_online_payment);
  IF p_from_drawer THEN
    INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, note)
    VALUES (l.o_id_business, (p ->> 'id_currency')::bigint, 1, l.o_id_staff, -(p ->> 'amount')::numeric, 0,
      CASE p ->> 'provider' WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END
        || ' · online payment ' || p_id_online_payment || ' given back')
    RETURNING id INTO v_cash;
    PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_cash, 'insert', pg_catalog.jsonb_build_object(
      'amount', -(p ->> 'amount')::numeric, 'id_currency', (p ->> 'id_currency')::bigint, 'id_online_payment', p_id_online_payment), l.o_id_staff, NULL);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'customer_online_payment', p_id_online_payment, 'update', pg_catalog.jsonb_build_object(
    'status', 'refunded', 'from_drawer', p_from_drawer, 'amount', (p ->> 'amount')::numeric, 'id_currency', (p ->> 'id_currency')::bigint),
    l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id', p_id_online_payment, 'id_add_take_money', v_cash));
END
$$;
ALTER FUNCTION public.give_back_online_payment(uuid, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.give_back_online_payment(uuid, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.give_back_online_payment(uuid, bigint, boolean) TO authenticated;
