-- start_debt_payment(p_request_key uuid, p_id_business bigint, p_id_debt bigint, p_amount numeric DEFAULT NULL,
--   p_provider text DEFAULT 'zaincash') RETURNS jsonb   [K]
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 12 (owner, 2026-12-13): a customer pays a debt a place put on their app account
--            online, from the app's Debts, with the place's own ZainCash, FastPay or Qi Card. All that is still owed on it, or
--            part of it (an amount they type). The database works out what is owed; the phone sends only which debt and, for a
--            part, the amount (MINIMUM INPUT RULE). It saves the try as 'pending' with the debt's bill and business customer;
--            the payment-gateway cloud function starts the payment, and once the provider says paid it goes on that debt as a
--            debt payment (fn_take_online_debt_payment).
--            Only a debt the customer confirmed (DEBT CONFIRMATION RULE): one waiting for their answer, or denied, is not
--            theirs to pay yet (DEBT_NOT_CONFIRMED).
--            What is owed counts the tries still on their way: waiting on the provider's page (fn_online_payment_holds), and on
--            a hybrid business, paid ones its shop PC has not put on the debt yet, or whose debt payment has not reached the
--            cloud yet. Why: the cloud learns of the debt payment only when the shop PC syncs it, so a second tap a minute
--            later would pay the same debt twice. Example: Ahmed owes 20,000 and pays it with ZainCash; he taps Pay again 30
--            seconds later and is told a payment is still going through (PAYMENT_WAITING), not charged 20,000 more.
-- INPUTS:    p_request_key   the tap's key (REQUEST KEY RULE: a "Try again" gives the same try back; the same key with another
--                            debt, amount or provider is REQUEST_KEY_REUSED)
--            p_id_business   the place the debt is with
--            p_id_debt       the debt, as list_my_debts gives it (debt_confirmation.id)
--            p_amount        NULL: all that is still owed; else the part to pay, a whole number of the provider's step
--                            (fn_online_payment_step, 0342: whole dinars for ZainCash, FastPay and Qi Card)
--            p_provider      'zaincash', 'fastpay' or 'qicard', one the owner switched on
-- OUTPUT:    {"id": the try, "amount", "slug": the place's link name, "id_reservation": the debt's bill}
-- TABLES:    debt_confirmation (lock), reservation_transaction (read), reservation, business_customer (lock), business,
--            business_sync, business_payment_gateway, currency (read), customer_online_payment (read, insert), request_key
-- LOCKS:     the business lock (fn_block_on_lockdown) → the tap's key → the debt's bill → its business customer (FOR UPDATE, the
--            order every debt writer keeps) → the debt's question row (FOR UPDATE, as answer_debt), so two taps count each
--            other's tries and an answer cannot change under it
-- CHECKS:    a customer login (NO_PERMISSION); a key (INVALID_VALUE), not used before for another payment (REQUEST_KEY_REUSED);
--            the debt this customer's, of this account and this place, and not reversed/moved (NOT_FOUND, 0432); confirmed (DEBT_NOT_CONFIRMED); the place
--            open and paid up (BUSINESS_CLOSED, SUBSCRIPTION_EXPIRED); not moving between the cloud and its shop PC
--            (PAYMENTS_PAUSED); the provider switched on (PAYMENTS_OFF), the base currency the Iraqi dinar (GATEWAY_CURRENCY);
--            something still owed that no try is already paying (NOTHING_TO_PAY, PAYMENT_WAITING); a part above 0, a whole number of the step and at
--            most what is owed (NEGATIVE_VALUE, AMOUNT_DECIMALS, NUMBER_TOO_BIG, OVERPAY)
-- RECORD:    the try itself (customer_online_payment); no Log row (the customer is not staff)
-- CALLED BY: cloud/functions/payment-gateway (action "start_debt"), with the customer's own login
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', the customer from the login.
-- ERRORS:    NO_PERMISSION, INVALID_VALUE, REQUEST_KEY_REUSED, NOT_FOUND, DEBT_NOT_CONFIRMED, BUSINESS_CLOSED, SUBSCRIPTION_EXPIRED,
--            PAYMENTS_PAUSED, PAYMENTS_OFF, GATEWAY_CURRENCY, NOTHING_TO_PAY, PAYMENT_WAITING, NEGATIVE_VALUE, AMOUNT_DECIMALS,
--            NUMBER_TOO_BIG, OVERPAY

CREATE FUNCTION public.start_debt_payment(p_request_key uuid, p_id_business bigint, p_id_debt bigint, p_amount numeric DEFAULT NULL,
                                          p_provider text DEFAULT 'zaincash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_first jsonb; d record; b record; v_status text; v_gateway bigint; v_currency bigint; v_waiting numeric;
  v_left numeric; v_amount numeric; v_id bigint; v_step numeric;
BEGIN
  v_me := public.fn_customer_login();
  IF p_request_key IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a request key is needed', 'customer_online_payment', NULL);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  v_first := public.fn_request_key_begin(p_id_business, p_request_key, 'start_debt_payment', pg_catalog.jsonb_build_object(
    'customer', v_me, 'debt', p_id_debt, 'amount', p_amount, 'provider', COALESCE(p_provider, 'zaincash')));
  IF v_first IS NOT NULL THEN
    RETURN v_first;
  END IF;
  -- a key already on a try of this customer's (a bill's, or at another place): never a second try with it
  IF EXISTS (SELECT 1 FROM public.customer_online_payment WHERE id_customer = v_me AND request_key = p_request_key) THEN
    PERFORM public.fn_raise('REQUEST_KEY_REUSED', 'this tap was already used for another payment', 'customer_online_payment', NULL);
  END IF;

  SELECT t.id_reservation, t.id_business_customer, t.id AS id_tx INTO d
    FROM public.debt_confirmation q
    JOIN public.reservation_transaction t ON t.id_business = q.id_business AND t.id = q.id_reservation_transaction
   WHERE q.id_business = p_id_business AND q.id = p_id_debt AND q.id_customer = v_me
     AND q.created_at >= public.fn_rls_customer_since()   -- an old account's debt is not this account's (0082)
     AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                      WHERE x.id_business = t.id_business AND x.id_reversed_transaction = t.id);   -- reversed/moved debt (0432)
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such debt of yours at this place', 'debt_confirmation', p_id_debt);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = d.id_reservation FOR UPDATE;
  PERFORM 1 FROM public.business_customer WHERE id_business = p_id_business AND id = d.id_business_customer FOR UPDATE;
  SELECT status INTO v_status FROM public.debt_confirmation WHERE id_business = p_id_business AND id = p_id_debt FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction x
              WHERE x.id_business = p_id_business AND x.id_reversed_transaction = d.id_tx) THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such debt of yours at this place', 'debt_confirmation', p_id_debt);
  END IF;
  IF v_status <> 'confirmed' THEN
    PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'confirm this debt before you pay it', 'debt_confirmation', p_id_debt);
  END IF;
  SELECT closed_at, subscribed_until, organization_slug, sync_type INTO b FROM public.business WHERE id = p_id_business;
  IF b.closed_at IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', 'this place is closed', 'business', p_id_business);
  END IF;
  IF b.subscribed_until IS NULL OR b.subscribed_until < pg_catalog.now() THEN
    PERFORM public.fn_raise('SUBSCRIPTION_EXPIRED', 'this place does not take payments online right now', 'business', p_id_business);
  END IF;
  IF (SELECT switch_requested_to FROM public.business_sync WHERE id_business = p_id_business) IS NOT NULL THEN
    PERFORM public.fn_raise('PAYMENTS_PAUSED', 'this place is moving between the cloud and its shop PC; pay the cashier', 'business_sync', p_id_business);
  END IF;
  SELECT id INTO v_gateway FROM public.business_payment_gateway
   WHERE id_business = p_id_business AND provider = COALESCE(p_provider, 'zaincash') AND is_enabled;
  IF v_gateway IS NULL THEN
    PERFORM public.fn_raise('PAYMENTS_OFF', 'this place does not take payments online', 'business_payment_gateway', p_id_business);
  END IF;
  SELECT id INTO v_currency FROM public.currency WHERE id_business = p_id_business AND is_base AND code = 'IQD';
  IF v_currency IS NULL THEN
    PERFORM public.fn_raise('GATEWAY_CURRENCY', 'online payments take Iraqi dinars only', 'currency', p_id_business);
  END IF;

  -- the tries on their way to this debt: on the provider's page, or (hybrid) paid but not in the cloud's debt yet
  SELECT COALESCE(SUM(p.amount), 0) INTO v_waiting FROM public.customer_online_payment p
   WHERE p.id_business = p_id_business AND p.id_reservation = d.id_reservation AND p.id_business_customer = d.id_business_customer
     AND ((p.status = 'pending' AND public.fn_online_payment_holds(p.provider_ref, p.created_at))
       -- not on a bill yet (0339): one the cloud put on the debt before the move to the shop PC is never taken, and counted
       -- here it held that much of the debt forever
       OR (b.sync_type = 'hybrid' AND p.status = 'paid' AND p.taken_at IS NULL AND p.id_reservation_transaction IS NULL)
       OR (b.sync_type = 'hybrid' AND p.status = 'paid' AND p.id_reservation_transaction IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction t
                            WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction)));
  -- exact, then down to the provider's step, the one rounding an online payment has (fn_online_payment_step, 0342)
  v_step := public.fn_online_payment_step(COALESCE(p_provider, 'zaincash'));
  v_left := pg_catalog.floor((public.fn_bill_open_debt(p_id_business, d.id_reservation, d.id_business_customer) - v_waiting) / v_step) * v_step;
  IF v_left <= 0 THEN
    PERFORM public.fn_raise(CASE WHEN v_waiting > 0 THEN 'PAYMENT_WAITING' ELSE 'NOTHING_TO_PAY' END,
      'nothing is left to pay online on this debt', 'debt_confirmation', p_id_debt);
  END IF;
  IF p_amount IS NULL THEN
    v_amount := v_left;
  ELSE
    PERFORM public.fn_check_amount(p_amount, 'customer_online_payment', NULL);
    IF p_amount <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'type an amount above 0', 'customer_online_payment', NULL);
    END IF;
    IF p_amount % v_step <> 0 THEN
      PERFORM public.fn_raise('AMOUNT_DECIMALS', 'this way of paying cannot charge that fraction', 'customer_online_payment', NULL);
    END IF;
    IF p_amount > v_left THEN
      PERFORM public.fn_raise('OVERPAY', pg_catalog.format('at most %s is left to pay', v_left), 'debt_confirmation', p_id_debt);
    END IF;
    v_amount := p_amount;
  END IF;

  INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway, amount,
    id_currency, request_key, id_business_customer)
  VALUES (p_id_business, d.id_reservation, v_me, v_gateway, v_amount, v_currency, p_request_key, d.id_business_customer)
  RETURNING id INTO v_id;
  RETURN public.fn_request_key_finish(p_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id', v_id, 'amount', v_amount, 'slug', b.organization_slug, 'id_reservation', d.id_reservation));
END
$$;
ALTER FUNCTION public.start_debt_payment(uuid, bigint, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_debt_payment(uuid, bigint, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_debt_payment(uuid, bigint, bigint, numeric, text) TO authenticated;
