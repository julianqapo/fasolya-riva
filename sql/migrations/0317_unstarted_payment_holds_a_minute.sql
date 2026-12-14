-- 0317_unstarted_payment_holds_a_minute.sql
--
-- RUNS ON:  cloud
-- WHAT:     a customer's online payment try that never got the provider's page (no provider_ref) holds its bill for 1 minute
--           instead of 15 (fn_online_payment_holds, used by start_online_payment and fn_online_payments_waiting), and gets no
--           page after that minute (set_online_payment_ref and trg_online_payment_ref_in_time: PAYMENT_TRY_FAILED; the
--           payment-gateway function then marks it failed).
-- WHY:      a try whose start broke before its page held the table for 15 minutes with nobody paying. Example: Sara's Pay
--           full of 48,000 never reached Qi Card's page (a database error); for 15 minutes Ali read "Someone at your table is
--           paying right now", and Riva's move to her shop PC waited. A save of the provider's id after that minute is
--           refused, so two people never pay the same money: Ali may already be paying the 48,000.
-- SAFE:     functions and a trigger only. A try waiting now without its id was already over a start's 20 seconds.
-- MATCHES:  sql/rpc/fn_online_payment_holds.sql, sql/rpc/start_online_payment.sql, sql/rpc/fn_online_payments_waiting.sql,
--           sql/rpc/set_online_payment_ref.sql, sql/triggers/fn_online_payment_ref_in_time.sql,
--           sql/tables/customer_online_payment.sql (TRIGGERS); sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 7.

-- rpc/fn_online_payment_holds.sql
CREATE FUNCTION public.fn_online_payment_holds(p_provider_ref text, p_created_at timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT p_created_at > pg_catalog.now() - CASE WHEN p_provider_ref IS NULL THEN interval '1 minute' ELSE interval '15 minutes' END
$$;
ALTER FUNCTION public.fn_online_payment_holds(text, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_holds(text, timestamptz) FROM PUBLIC;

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
   WHERE id_business = p_id_business AND id_reservation = v_bill AND status = 'pending' AND public.fn_online_payment_holds(provider_ref, created_at);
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

-- rpc/fn_online_payments_waiting.sql
CREATE OR REPLACE FUNCTION public.fn_online_payments_waiting(p_id_business bigint)
RETURNS integer
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.count(*)::integer
    FROM public.customer_online_payment p
    JOIN public.business b ON b.id = p.id_business
   WHERE p.id_business = p_id_business
     AND ((p.status = 'pending' AND public.fn_online_payment_holds(p.provider_ref, p.created_at))
       OR (p.status = 'paid' AND p.taken_at IS NULL AND p.id_reservation_transaction IS NULL AND b.sync_type = 'hybrid'))
$$;
ALTER FUNCTION public.fn_online_payments_waiting(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payments_waiting(bigint) FROM PUBLIC;

-- rpc/set_online_payment_ref.sql
CREATE OR REPLACE FUNCTION public.set_online_payment_ref(p_id_business bigint, p_id bigint, p_ref text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record;
BEGIN
  IF p_ref IS NULL OR pg_catalog.char_length(p_ref) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'ZainCash''s id is 1 to 100 characters', 'customer_online_payment', p_id);
  END IF;
  SELECT status, provider_ref, created_at INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' OR p.provider_ref IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this try already has ZainCash''s id or is finished', 'customer_online_payment', p_id);
  END IF;
  IF NOT public.fn_online_payment_holds(NULL, p.created_at) THEN
    PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET provider_ref = p_ref, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
END
$$;
ALTER FUNCTION public.set_online_payment_ref(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) TO fasolya_payments;

-- triggers/fn_online_payment_ref_in_time.sql
CREATE FUNCTION public.fn_online_payment_ref_in_time()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.provider_ref IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.provider_ref IS NULL)
     AND NOT public.fn_online_payment_holds(NULL, CASE WHEN TG_OP = 'INSERT' THEN NEW.created_at ELSE OLD.created_at END) THEN
    PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_ref_in_time() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_ref_in_time() FROM PUBLIC;

CREATE TRIGGER trg_online_payment_ref_in_time BEFORE INSERT OR UPDATE OF provider_ref ON public.customer_online_payment
  FOR EACH ROW EXECUTE FUNCTION public.fn_online_payment_ref_in_time();
