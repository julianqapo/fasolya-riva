-- 0314_pay_online_same_tap
--
-- RUNS ON: cloud
-- WHAT:    start_online_payment checks a "Try again" like every function that adds rows (REQUEST KEY RULE): the tap's key is
--          kept in request_key with what was asked (the customer, the choice, the amount, the provider); the same key with
--          other inputs is REQUEST_KEY_REUSED, and saves nothing. A key already on a try of this customer's with no
--          request_key row (made at another place, before this update, or over 2 days ago) gives that try back only at the
--          same place and with the same provider. The payment-gateway function now starts a try with the provider it was
--          saved with (cloud/functions/payment-gateway/handler.ts).
-- WHY:     Code review, 2026-12-13 (owner: fix). A "Try again" with another provider gave back the first try and the function
--          started it with the new provider, while the try still named the old one, which the confirmation and the sweep then
--          asked. Example: Sara's first tap (ZainCash, 30,000) stops at a database hiccup; she switches to Qi Card and taps
--          again; she pays 30,000 at Qi Card, ZainCash is asked about it, it is never recorded, and after 15 minutes table 4's
--          bill asks for the 30,000 again. The key was also looked for at every place: one used at another place gave that
--          place's try back with this place's link name.
-- SAFE:    The same function with the same inputs, replaced; no table changes (request_key exists on both). An app from before
--          still works: it sends a new key for a new choice, and the same key only for "Try again" of the same choice.
-- MATCHES: sql/rpc/start_online_payment.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 6

-- rpc/start_online_payment.sql
CREATE OR REPLACE FUNCTION public.start_online_payment(p_request_key uuid, p_id_business bigint, p_choice text, p_amount numeric,
                                            p_provider text DEFAULT 'zaincash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint; r record; b record; v_gateway bigint; v_currency bigint; v_waiting numeric; v_left numeric;
  v_mine numeric; v_amount numeric; v_id bigint; v_prev record; v_first jsonb;
BEGIN
  v_me := public.fn_customer_login();
  IF p_request_key IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a request key is needed', 'customer_online_payment', NULL);
  END IF;
  -- the business lock first, before the bill, the order every writer keeps (LOCK BEFORE READ RULE); a closed business stops here
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- a "Try again" after a lost reply: the same try, never a second one; the same key with other inputs is refused (0314)
  v_first := public.fn_request_key_begin(p_id_business, p_request_key, 'start_online_payment', pg_catalog.jsonb_build_object(
    'customer', v_me, 'choice', p_choice, 'amount', p_amount, 'provider', COALESCE(p_provider, 'zaincash')));
  IF v_first IS NOT NULL THEN
    RETURN v_first;
  END IF;
  -- the key on a try of this customer's with no request_key row: made at another place, or before 0314 (or over 2 days ago,
  -- cleanup_request_keys); the same try only at this place and with the same provider
  SELECT p.id, p.amount, p.id_reservation, p.id_business, g.provider INTO v_prev FROM public.customer_online_payment p
    JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
   WHERE p.id_customer = v_me AND p.request_key = p_request_key;
  IF FOUND THEN
    IF v_prev.id_business <> p_id_business OR v_prev.provider <> COALESCE(p_provider, 'zaincash') THEN
      PERFORM public.fn_raise('REQUEST_KEY_REUSED', 'this tap was already used for another payment', 'customer_online_payment', v_prev.id);
    END IF;
    RETURN public.fn_request_key_finish(p_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_prev.id,
      'amount', v_prev.amount, 'id_reservation', v_prev.id_reservation,
      'slug', (SELECT organization_slug FROM public.business WHERE id = p_id_business)));
  END IF;

  SELECT j.id_reservation INTO v_bill FROM public.join_table j
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN
    PERFORM public.fn_raise('NOT_SEATED', 'you are not seated at a bill of this place', 'join_table', NULL);
  END IF;
  SELECT final_total, paid, is_discharged INTO r FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  IF r.is_discharged THEN
    PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', v_bill);
  END IF;
  SELECT closed_at, subscribed_until, organization_slug INTO b FROM public.business WHERE id = p_id_business;
  IF b.closed_at IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', 'this place is closed', 'business', p_id_business);
  END IF;
  IF b.subscribed_until IS NULL OR b.subscribed_until < pg_catalog.now() THEN
    PERFORM public.fn_raise('SUBSCRIPTION_EXPIRED', 'this place does not take payments online right now', 'business', p_id_business);
  END IF;
  -- point 11 (0307): none while the place moves between the cloud and its shop PC, from the owner's request until the move
  -- ends or is cancelled; the move waits for the tries already started (fn_online_payments_waiting). The business lock above
  -- is the one request_mode_switch takes, so a try never begins in the middle of the request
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

  SELECT COALESCE(SUM(amount), 0) INTO v_waiting FROM public.customer_online_payment
   WHERE id_business = p_id_business AND id_reservation = v_bill AND status = 'pending' AND created_at > pg_catalog.now() - interval '15 minutes';
  v_left := pg_catalog.floor(r.final_total - r.paid - v_waiting);
  IF v_left <= 0 THEN
    PERFORM public.fn_raise(CASE WHEN v_waiting > 0 THEN 'PAYMENT_WAITING' ELSE 'NOTHING_TO_PAY' END,
      'nothing is left to pay online on this bill', 'reservation', v_bill);
  END IF;

  IF p_choice = 'full' THEN
    v_amount := v_left;
  ELSIF p_choice = 'mine' THEN
    -- my dishes with my share of the discount, as get_my_bill's my_total, less what I already paid or am paying online
    SELECT CASE WHEN rr.total > 0 THEN pg_catalog.round(COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) * rr.final_total / rr.total)
                ELSE COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) END INTO v_mine
      FROM public.reservation rr LEFT JOIN public.reservation_order o ON o.id_business = rr.id_business AND o.id_reservation = rr.id
       AND NOT o.is_deleted AND o.id_customer = v_me
     WHERE rr.id_business = p_id_business AND rr.id = v_bill GROUP BY rr.total, rr.final_total;
    v_mine := v_mine - (SELECT COALESCE(SUM(amount), 0) FROM public.customer_online_payment
      WHERE id_business = p_id_business AND id_reservation = v_bill AND id_customer = v_me
        AND (status = 'paid' OR (status = 'pending' AND created_at > pg_catalog.now() - interval '15 minutes')));
    v_amount := LEAST(pg_catalog.floor(v_mine), v_left);
    IF v_amount <= 0 THEN
      PERFORM public.fn_raise('NOTHING_TO_PAY', 'your dishes are paid', 'reservation', v_bill);
    END IF;
  ELSIF p_choice = 'custom' THEN
    PERFORM public.fn_check_amount(p_amount, 'customer_online_payment', NULL);
    IF p_amount IS NULL OR p_amount <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'type an amount above 0', 'customer_online_payment', NULL);
    END IF;
    IF p_amount <> pg_catalog.trunc(p_amount) THEN
      PERFORM public.fn_raise('AMOUNT_DECIMALS', 'Iraqi dinars have no decimals', 'customer_online_payment', NULL);
    END IF;
    IF p_amount > v_left THEN
      PERFORM public.fn_raise('OVERPAY', pg_catalog.format('at most %s is left to pay', v_left), 'reservation', v_bill);
    END IF;
    v_amount := p_amount;
  ELSE
    PERFORM public.fn_raise('INVALID_VALUE', 'choose full, mine or custom', 'customer_online_payment', NULL);
  END IF;

  INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway, amount,
    id_currency, request_key)
  VALUES (p_id_business, v_bill, v_me, v_gateway, v_amount, v_currency, p_request_key)
  RETURNING id INTO v_id;
  RETURN public.fn_request_key_finish(p_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id', v_id, 'amount', v_amount, 'slug', b.organization_slug, 'id_reservation', v_bill));
END
$$;
ALTER FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) TO authenticated;
