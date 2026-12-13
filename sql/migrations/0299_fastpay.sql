-- 0299_fastpay
--
-- RUNS ON: cloud
-- WHAT:    FastPay as a third online payment provider, and Qi Card offered to customers too (ONLINE PAYMENT GATEWAY RULE): business_payment_gateway takes
--          'fastpay' with its settings {store_id} (its store password in the Vault like every secret); payment_gateway_owner
--          accepts it; start_online_payment takes the way the customer chose (p_provider, default ZainCash); my_online_payment
--          says which provider a try is paid with; get_my_bill lists the ways switched on (pay_methods).
-- WHY:     The owner (2026-12-13): FastPay is widely used in Iraq and Kurdistan; Qi Card next, then both tested. Qi Card's
--          account was already accepted (0295); only paying with it was missing.
-- SAFE:    The provider CHECK is made wider (dropped and added again NOT VALID: no saved row can break it). start_online_payment
--          is dropped and made again with one new input that has a default, so an older app's call still finds it.
-- MATCHES: sql/tables/business_payment_gateway.sql, sql/rpc/fn_payment_gateway_settings_ok.sql, sql/rpc/payment_gateway_owner.sql,
--          sql/rpc/my_online_payment.sql, sql/rpc/start_online_payment.sql, sql/rpc/get_my_bill.sql

ALTER TABLE public.business_payment_gateway DROP CONSTRAINT business_payment_gateway_provider_check;
ALTER TABLE public.business_payment_gateway ADD CONSTRAINT business_payment_gateway_provider_check
  CHECK (provider IN ('zaincash', 'qicard', 'fastpay')) NOT VALID;

-- sql/rpc/fn_payment_gateway_settings_ok.sql
CREATE OR REPLACE FUNCTION public.fn_payment_gateway_settings_ok(p_provider text, p_settings jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_typeof(p_settings) = 'object' AND CASE p_provider
    WHEN 'zaincash' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['client_id']
      AND pg_catalog.jsonb_typeof(p_settings -> 'client_id') = 'string'
      AND (p_settings ->> 'client_id') ~ '^[A-Za-z0-9._-]{8,100}$'
    WHEN 'qicard' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['terminal_id', 'username']
      AND pg_catalog.jsonb_typeof(p_settings -> 'terminal_id') = 'string' AND pg_catalog.jsonb_typeof(p_settings -> 'username') = 'string'
      AND (p_settings ->> 'terminal_id') ~ '^[^[:cntrl:]]{1,100}$' AND (p_settings ->> 'username') ~ '^[^[:cntrl:]]{1,100}$'
    WHEN 'fastpay' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['store_id']
      AND pg_catalog.jsonb_typeof(p_settings -> 'store_id') = 'string'
      AND (p_settings ->> 'store_id') ~ '^[A-Za-z0-9._-]{3,64}$'
    ELSE false END, false)
$$;
ALTER FUNCTION public.fn_payment_gateway_settings_ok(text, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_payment_gateway_settings_ok(text, jsonb) FROM PUBLIC;

-- sql/rpc/payment_gateway_owner.sql
CREATE OR REPLACE FUNCTION public.payment_gateway_owner(p_provider text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; g record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, made in the last 10 minutes
  IF p_provider IS NULL OR p_provider NOT IN ('zaincash', 'qicard', 'fastpay') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose zaincash, qicard or fastpay', 'business_payment_gateway', l.o_id_business);
  END IF;
  SELECT secret_id, is_test_mode INTO g FROM public.business_payment_gateway WHERE id_business = l.o_id_business AND provider = p_provider;
  RETURN pg_catalog.jsonb_build_object('id_business', l.o_id_business, 'id_staff', l.o_id_staff,
    'secret_id', g.secret_id, 'is_test_mode', g.is_test_mode);
END
$$;
ALTER FUNCTION public.payment_gateway_owner(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.payment_gateway_owner(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.payment_gateway_owner(text) TO authenticated;

-- sql/rpc/my_online_payment.sql
CREATE OR REPLACE FUNCTION public.my_online_payment(p_id_business bigint, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v jsonb;
BEGIN
  v_me := public.fn_customer_login();
  SELECT pg_catalog.jsonb_build_object('id', p.id, 'status', p.status, 'provider_ref', p.provider_ref, 'amount', p.amount, 'provider', g.provider) INTO v
    FROM public.customer_online_payment p
    LEFT JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
   WHERE p.id_business = p_id_business AND p.id = p_id AND p.id_customer = v_me;
  IF v IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment of yours', 'customer_online_payment', p_id);
  END IF;
  RETURN v;
END
$$;
ALTER FUNCTION public.my_online_payment(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.my_online_payment(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.my_online_payment(bigint, bigint) TO authenticated;

DROP FUNCTION public.start_online_payment(uuid, bigint, text, numeric);

-- sql/rpc/start_online_payment.sql
CREATE FUNCTION public.start_online_payment(p_request_key uuid, p_id_business bigint, p_choice text, p_amount numeric,
                                            p_provider text DEFAULT 'zaincash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint; r record; b record; v_gateway bigint; v_currency bigint; v_waiting numeric; v_left numeric;
  v_mine numeric; v_amount numeric; v_id bigint; v_prev record;
BEGIN
  v_me := public.fn_customer_login();
  IF p_request_key IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a request key is needed', 'customer_online_payment', NULL);
  END IF;
  -- the business lock first, before the bill, the order every writer keeps (LOCK BEFORE READ RULE); a closed business stops here
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- a "Try again" after a lost reply: the same try, never a second one
  SELECT p.id, p.amount, p.id_reservation INTO v_prev FROM public.customer_online_payment p
   WHERE p.id_customer = v_me AND p.request_key = p_request_key;
  IF FOUND THEN
    RETURN pg_catalog.jsonb_build_object('id', v_prev.id, 'amount', v_prev.amount, 'id_reservation', v_prev.id_reservation,
      'slug', (SELECT organization_slug FROM public.business WHERE id = p_id_business));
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
  RETURN pg_catalog.jsonb_build_object('id', v_id, 'amount', v_amount, 'slug', b.organization_slug, 'id_reservation', v_bill);
END
$$;
ALTER FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) TO authenticated;

-- sql/rpc/get_my_bill.sql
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
           'online', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'status', p.status,
             'created_at', p.created_at, 'paid_at', p.paid_at) ORDER BY p.created_at DESC) FROM public.customer_online_payment p
             WHERE p.id_business = r.id_business AND p.id_reservation = r.id AND p.id_customer = v_me), '[]'::jsonb),
           'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_product', x.id_product, 'quantity', x.q,
             'price', x.price_sell, 'mine', x.mine) ORDER BY x.id_product, x.price_sell, x.mine) FROM (SELECT id_product, price_sell, COALESCE(id_customer = v_me, false) mine, SUM(quantity) q
             FROM public.reservation_order WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted
             GROUP BY id_product, price_sell, COALESCE(id_customer = v_me, false)) x), '[]'::jsonb),
           -- my share of the bill's discount, in proportion to what I ordered (0293): 10% off the bill is 10% off mine; 5,000 off
           -- a table where my dishes are 30% of it takes 1,500 off mine
           'my_total', (SELECT CASE WHEN r.total > 0 THEN pg_catalog.round(COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) * r.final_total / r.total)
                                    ELSE COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) END FROM public.reservation_order o
             WHERE o.id_business = r.id_business AND o.id_reservation = r.id AND NOT o.is_deleted AND o.id_customer = v_me))
            FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = v_bill);
END
$$;
ALTER FUNCTION public.get_my_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_bill(bigint) TO authenticated;
