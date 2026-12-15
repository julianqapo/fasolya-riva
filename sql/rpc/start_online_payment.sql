-- start_online_payment(p_request_key uuid, p_id_business bigint, p_choice text, p_amount numeric, p_provider text DEFAULT 'zaincash')
--   RETURNS jsonb   [K]
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 6: a customer seated at a bill starts paying it online with the business's own
--            ZainCash account. Three choices (owner, 2026-12-13): "full" (all that is left on the table's bill), "mine" (my
--            own dishes, my share of the discount, less what I already paid online on it) and "custom" (an amount I type, up
--            to what is left). The database works out the amount; the phone sends only the choice, and the amount only for
--            "custom" (MINIMUM INPUT RULE). It saves the try as 'pending'; the payment-gateway cloud function then starts the
--            ZainCash payment and sends the customer to ZainCash's page.
--            What is left counts the tries still waiting (pending and holding the bill, fn_online_payment_holds: 15 minutes
--            once the provider gave its page, 1 minute before, 0317), so two people at one table who both tap "Pay full"
--            never pay the bill twice. Example: 40,000 left; Sara pays full; while she is on
--            ZainCash's page, Ali's "Pay full" is refused (PAYMENT_WAITING) instead of taking 40,000 more.
            On a hybrid business it also counts the tries already paid that the cloud's bill does not show yet (the shop PC
            has not taken them, or their payment row has not synced back), as start_debt_payment does (0338). Why: the bill
            lives on the shop PC, so the cloud's reservation.paid stays 0 until the PC takes the payment and syncs, which
            takes up to 20 seconds, or the whole outage. Example: Sara's 40,000 is paid; Ali's "Pay full" a few seconds later
            asked for 40,000 more.
-- INPUTS:    p_request_key   the tap's key (REQUEST KEY RULE: a "Try again" gives the same try back; the same key with another
--                            choice, amount, provider or place is REQUEST_KEY_REUSED, 0314)
--            p_id_business   the place the customer sits at
--            p_choice        'full', 'mine' or 'custom'
--            p_amount        for 'custom' only: the amount in Iraqi dinars, whole; NULL otherwise
--            p_provider      the way the customer chose: 'zaincash', 'fastpay' or 'qicard' (0299; an app from before sends none: ZainCash),
--                            one the owner switched on (its logins passed their test)
-- OUTPUT:    {"id": the try, "amount", "slug": the place's link name, "id_reservation"}
-- TABLES:    join_table, reservation (lock), reservation_order, business, business_sync, business_payment_gateway, currency (read),
--            customer_online_payment (read, insert), reservation_transaction (read: a hybrid paid try's row reached the cloud), request_key (insert, read: fn_request_key_begin, fn_request_key_finish)
-- LOCKS:     the business lock (fn_block_on_lockdown) → the tap's key (request_key's UNIQUE) → the bill (FOR UPDATE), so two taps
--            at one table count each other's tries
-- CHECKS:    a customer login (NO_PERMISSION); a key (INVALID_VALUE), not used before for another choice, amount, provider or
--            place (REQUEST_KEY_REUSED, 0314); seated at an open bill of that place (NOT_SEATED,
--            BILL_CLOSED); the place open and paid up (BUSINESS_CLOSED, SUBSCRIPTION_EXPIRED); not moving between the cloud and
--            its shop PC (PAYMENTS_PAUSED, point 11, 0307); the chosen provider switched on
--            (PAYMENTS_OFF) and its base currency the Iraqi dinar (GATEWAY_CURRENCY); something left that no one is already
--            paying (NOTHING_TO_PAY, PAYMENT_WAITING); a known choice (INVALID_VALUE); a custom amount above 0, whole and
--            at most what is left (NEGATIVE_VALUE, AMOUNT_DECIMALS, NUMBER_TOO_BIG, OVERPAY)
-- RECORD:    the try itself (customer_online_payment); no Log row (the customer is not staff, and a hybrid business's
--            cloud Log is read only)
-- CALLED BY: cloud/functions/payment-gateway (action "start"), with the customer's own login
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', the customer from the login.
-- WHY THE KEY IS CHECKED (0314): a "Try again" after a failure the customer saw used to give back the first tap's try, even
--            with another provider chosen, and the payment-gateway function started it with the new one while the try still
--            named the old. Example: Sara's first tap (ZainCash, 30,000) stops at a database hiccup; she switches to Qi Card and
--            taps again; she pays 30,000 at Qi Card, the try is asked about at ZainCash, never recorded, and after 15 minutes
--            the bill asks for it again. Now that tap is REQUEST_KEY_REUSED, and the app's next tap is a new try. The key is
--            also looked for only at this place: one used at another place gave that place's try back with this place's link.
-- ERRORS:    NO_PERMISSION, INVALID_VALUE, REQUEST_KEY_REUSED, NOT_SEATED, BILL_CLOSED, BUSINESS_CLOSED, SUBSCRIPTION_EXPIRED, PAYMENTS_PAUSED, PAYMENTS_OFF,
--            GATEWAY_CURRENCY, NOTHING_TO_PAY, PAYMENT_WAITING, NEGATIVE_VALUE, AMOUNT_DECIMALS, NUMBER_TOO_BIG, OVERPAY

CREATE FUNCTION public.start_online_payment(p_request_key uuid, p_id_business bigint, p_choice text, p_amount numeric,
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
  SELECT closed_at, subscribed_until, organization_slug, sync_type INTO b FROM public.business WHERE id = p_id_business;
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

  -- the tries on their way to this bill (0338): on the provider's page, or (hybrid) paid but not in the cloud's bill yet, as
  -- start_debt_payment counts them. Why: a hybrid bill lives on the shop PC, so a paid try reaches the cloud's
  -- reservation.paid only after the PC takes it and syncs; counting only the waiting ones let Ali pay the whole bill again
  -- in those seconds. Example: Sara pays 40,000 for table 4; the cloud's bill still says 0 paid, and Ali's Pay full asked
  -- for 40,000 more.
  SELECT COALESCE(SUM(p.amount), 0) INTO v_waiting FROM public.customer_online_payment p
   WHERE p.id_business = p_id_business AND p.id_reservation = v_bill
     AND ((p.status = 'pending' AND public.fn_online_payment_holds(p.provider_ref, p.created_at))
       OR (b.sync_type = 'hybrid' AND p.status = 'paid' AND p.taken_at IS NULL)
       OR (b.sync_type = 'hybrid' AND p.status = 'paid' AND p.id_reservation_transaction IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction t
                            WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction)));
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
        AND (status = 'paid' OR (status = 'pending' AND public.fn_online_payment_holds(provider_ref, created_at))));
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
