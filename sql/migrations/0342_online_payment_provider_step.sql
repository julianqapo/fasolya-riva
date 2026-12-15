-- 0342_online_payment_provider_step.sql
--
-- RUNS ON:  cloud
-- WHAT:     an online payment has one rounding: the amount charged goes down to the provider's step, the smallest amount it can
--           charge (new fn_online_payment_step: whole dinars for ZainCash, FastPay and Qi Card). Every other amount is exact:
--           get_my_bill's my_total and fn_bill_online_amounts' mine no longer round each dish to a whole number. A custom amount
--           must be a whole number of the step (AMOUNT_DECIMALS), in start_online_payment and start_debt_payment.
-- WHY:      owner, 2026-12-15: "we will be adding new payments that will support usd, and cad ... pay without any rounding".
--           The step belongs to the provider (a currency has no decimals, 0244), so a cent provider is added with 0.01 and
--           nothing else changes. Example: in a USD business a $3.50 coffee and a $2.50 tea showed "Only mine: $7" of a $6 bill
--           (audit #15); now $6.00.
-- SAFE:     functions only; no input changes. With a step of 1 for all three providers, every amount charged is the same as
--           0339's, but Pay mine: one's share is now exact before it goes down to whole dinars, so it can be up to a dinar per
--           dish different from before.
-- MATCHES:  sql/rpc/fn_online_payment_step.sql, sql/rpc/fn_bill_online_amounts.sql, sql/rpc/start_online_payment.sql,
--           sql/rpc/start_debt_payment.sql, sql/rpc/get_my_bill.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 7.
-- TESTS:    sql_test/attack/106_pay_online_amounts.sql

-- rpc/fn_online_payment_step.sql
CREATE FUNCTION public.fn_online_payment_step(p_provider text)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_provider IN ('zaincash', 'fastpay', 'qicard') THEN 1::numeric END
$$;
ALTER FUNCTION public.fn_online_payment_step(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_step(text) FROM PUBLIC;

-- rpc/fn_bill_online_amounts.sql
CREATE OR REPLACE FUNCTION public.fn_bill_online_amounts(p_id_business bigint, p_id_reservation bigint, p_id_customer uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v_mode text; r record; v_pending numeric; v_left numeric; v_mine numeric; v_step numeric;
BEGIN
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  SELECT final_total, total, paid INTO r FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation;
  SELECT COALESCE(SUM(p.amount), 0) INTO v_pending FROM public.customer_online_payment p
   WHERE p.id_business = p_id_business AND p.id_reservation = p_id_reservation
     AND ((p.status = 'pending' AND public.fn_online_payment_holds(p.provider_ref, p.created_at))
       -- not taken by the shop PC and not on a bill: a payment the cloud already put on its bill before the move to the shop PC
       -- has its row, is never listed for the PC (list_online_payments), and must not count forever
       OR (v_mode = 'hybrid' AND p.status = 'paid' AND p.taken_at IS NULL AND p.id_reservation_transaction IS NULL)
       OR (v_mode = 'hybrid' AND p.status = 'paid' AND p.id_reservation_transaction IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction t
                            WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction)));
  SELECT COALESCE(MAX(public.fn_online_payment_step(g.provider)), 0.001) INTO v_step FROM public.business_payment_gateway g
   WHERE g.id_business = p_id_business AND g.is_enabled;
  v_left := GREATEST(pg_catalog.floor((r.final_total - r.paid - v_pending) / v_step) * v_step, 0);
  -- my dishes with my share of the discount, as get_my_bill's my_total, less what I already paid or am paying online
  SELECT CASE WHEN r.total > 0 THEN pg_catalog.round(COALESCE(SUM(o.quantity * o.price_sell), 0) * r.final_total / r.total, 3)
              ELSE COALESCE(SUM(o.quantity * o.price_sell), 0) END INTO v_mine
    FROM public.reservation_order o
   WHERE o.id_business = p_id_business AND o.id_reservation = p_id_reservation AND NOT o.is_deleted AND o.id_customer = p_id_customer;
  v_mine := v_mine - (SELECT COALESCE(SUM(amount), 0) FROM public.customer_online_payment
    WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND id_customer = p_id_customer
      AND (status = 'paid' OR (status = 'pending' AND public.fn_online_payment_holds(provider_ref, created_at))));
  RETURN pg_catalog.jsonb_build_object('pending', v_pending, 'left', v_left,
    'mine', GREATEST(LEAST(pg_catalog.floor(v_mine / v_step) * v_step, v_left), 0));
END
$$;
ALTER FUNCTION public.fn_bill_online_amounts(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_online_amounts(bigint, bigint, uuid) FROM PUBLIC;

-- rpc/start_online_payment.sql
CREATE OR REPLACE FUNCTION public.start_online_payment(p_request_key uuid, p_id_business bigint, p_choice text, p_amount numeric,
                                            p_provider text DEFAULT 'zaincash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint; r record; b record; v_gateway bigint; v_currency bigint; v_waiting numeric; v_left numeric;
  v_amounts jsonb; v_amount numeric; v_id bigint; v_prev record; v_first jsonb;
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

  -- what is on its way, and what is left and mine: one calculation with the Pay online window (fn_bill_online_amounts, 0339):
  -- the tries on the provider's page and, on a hybrid business, those paid but not in the cloud's bill yet (0338)
  v_amounts := public.fn_bill_online_amounts(p_id_business, v_bill, v_me);
  v_waiting := (v_amounts ->> 'pending')::numeric;
  v_left := (v_amounts ->> 'left')::numeric;   -- down to the provider's step (fn_online_payment_step, 0342), as the window shows
  IF v_left <= 0 THEN
    PERFORM public.fn_raise(CASE WHEN v_waiting > 0 THEN 'PAYMENT_WAITING' ELSE 'NOTHING_TO_PAY' END,
      'nothing is left to pay online on this bill', 'reservation', v_bill);
  END IF;

  IF p_choice = 'full' THEN
    v_amount := v_left;
  ELSIF p_choice = 'mine' THEN
    v_amount := (v_amounts ->> 'mine')::numeric;   -- my dishes with my share of the discount, less what I paid or am paying
    IF v_amount <= 0 THEN
      PERFORM public.fn_raise('NOTHING_TO_PAY', 'your dishes are paid', 'reservation', v_bill);
    END IF;
  ELSIF p_choice = 'custom' THEN
    PERFORM public.fn_check_amount(p_amount, 'customer_online_payment', NULL);
    IF p_amount IS NULL OR p_amount <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'type an amount above 0', 'customer_online_payment', NULL);
    END IF;
    IF p_amount % public.fn_online_payment_step(COALESCE(p_provider, 'zaincash')) <> 0 THEN   -- whole dinars for today's three (0342)
      PERFORM public.fn_raise('AMOUNT_DECIMALS', 'this way of paying cannot charge that fraction', 'customer_online_payment', NULL);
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

-- rpc/start_debt_payment.sql
CREATE OR REPLACE FUNCTION public.start_debt_payment(p_request_key uuid, p_id_business bigint, p_id_debt bigint, p_amount numeric DEFAULT NULL,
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

  SELECT t.id_reservation, t.id_business_customer INTO d
    FROM public.debt_confirmation q
    JOIN public.reservation_transaction t ON t.id_business = q.id_business AND t.id = q.id_reservation_transaction
   WHERE q.id_business = p_id_business AND q.id = p_id_debt AND q.id_customer = v_me
     AND q.created_at >= public.fn_rls_customer_since();   -- an old account's debt is not this account's (0082)
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such debt of yours at this place', 'debt_confirmation', p_id_debt);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = d.id_reservation FOR UPDATE;
  PERFORM 1 FROM public.business_customer WHERE id_business = p_id_business AND id = d.id_business_customer FOR UPDATE;
  SELECT status INTO v_status FROM public.debt_confirmation WHERE id_business = p_id_business AND id = p_id_debt FOR UPDATE;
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

-- rpc/get_my_bill.sql
CREATE OR REPLACE FUNCTION public.get_my_bill(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint; v_since timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  SELECT j.id, j.id_reservation, j.created_at INTO v_join, v_bill, v_since FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN RETURN NULL; END IF;
  RETURN (SELECT pg_catalog.jsonb_build_object('id_reservation', r.id, 'join_token', r.join_token, 'total', r.total, 'final_total', r.final_total,
           'paid', r.paid, 'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = r.id_business AND pl.id = r.id_place),
           'since', v_since, 'bill_requested_at', r.bill_requested_at,
           -- ONLINE PAYMENT GATEWAY RULE (0296): whether "Pay online" is offered (ZainCash switched on, the base currency the
           -- Iraqi dinar), and my own online payments on this bill, newest first
           'pay_online', EXISTS (SELECT 1 FROM public.business_payment_gateway g WHERE g.id_business = r.id_business AND g.provider IN ('zaincash', 'fastpay', 'qicard') AND g.is_enabled)
             AND EXISTS (SELECT 1 FROM public.currency c WHERE c.id_business = r.id_business AND c.is_base AND c.code = 'IQD'),
           -- the ways switched on (0299), the customer's choice in the Pay online window; none unless the base currency is the dinar
           'pay_methods', CASE WHEN EXISTS (SELECT 1 FROM public.currency c WHERE c.id_business = r.id_business AND c.is_base AND c.code = 'IQD')
             THEN COALESCE((SELECT pg_catalog.jsonb_agg(g.provider ORDER BY g.provider DESC) FROM public.business_payment_gateway g
                             WHERE g.id_business = r.id_business AND g.provider IN ('zaincash', 'fastpay', 'qicard') AND g.is_enabled), '[]'::jsonb)
             ELSE '[]'::jsonb END,
           -- what Pay online charges, worked out as start_online_payment does (fn_bill_online_amounts, 0339): {pending, left,
           -- mine}, so the window shows what is pending and exactly what each choice will charge
           'pay_amounts', public.fn_bill_online_amounts(r.id_business, r.id, v_me),
           'online', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'status', p.status,
             'created_at', p.created_at, 'paid_at', p.paid_at) ORDER BY p.created_at DESC) FROM public.customer_online_payment p
             WHERE p.id_business = r.id_business AND p.id_reservation = r.id AND p.id_customer = v_me), '[]'::jsonb),
           'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_product', x.id_product, 'quantity', x.q,
             'price', x.price_sell, 'mine', x.mine) ORDER BY x.id_product, x.price_sell, x.mine) FROM (SELECT id_product, price_sell, COALESCE(id_customer = v_me, false) mine, SUM(quantity) q
             FROM public.reservation_order WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted
             GROUP BY id_product, price_sell, COALESCE(id_customer = v_me, false)) x), '[]'::jsonb),
           -- my share of the bill's discount, in proportion to what I ordered (0293): 10% off the bill is 10% off mine; 5,000 off
           -- a table where my dishes are 30% of it takes 1,500 off mine. Exact (0342), to the database's 3 decimals: each dish was
           -- rounded to a whole number, so a $3.50 coffee and a $2.50 tea showed $7 of a $6 bill
           'my_total', (SELECT CASE WHEN r.total > 0 THEN pg_catalog.round(COALESCE(SUM(o.quantity * o.price_sell), 0) * r.final_total / r.total, 3)
                                    ELSE COALESCE(SUM(o.quantity * o.price_sell), 0) END FROM public.reservation_order o
             WHERE o.id_business = r.id_business AND o.id_reservation = r.id AND NOT o.is_deleted AND o.id_customer = v_me))
            FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = v_bill);
END
$$;
ALTER FUNCTION public.get_my_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_bill(bigint) TO authenticated;
