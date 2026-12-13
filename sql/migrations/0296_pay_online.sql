-- 0296_pay_online
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 6, the customer's "Pay online" with the business's own ZainCash account (owner,
--          2026-12-13): three choices, "full" (all that is left), "mine" (my dishes with my share of the discount) and
--          "custom" (an amount up to what is left), worked out by the database; the try saved pending; ZainCash's id kept
--          on it; the payment-gateway cloud function asks ZainCash and finishes it: paid, on a business on the cloud the
--          bill gets a card payment with no staff member at once; failed, with ZainCash's reason.
--          - customer_online_payment: request_key, one try per tap (REQUEST KEY RULE);
--          - start_online_payment and my_online_payment (customers), set_online_payment_ref and finish_online_payment
--            (fasolya_payments only);
--          - get_my_bill also says whether "Pay online" is offered and lists the customer's own online payments.
-- WHY:     A seated customer pays from the phone without waiting for the cashier; the money goes straight into the
--          business's own ZainCash account. Example: Sara at table 4 taps Pay mine, pays 18,000 IQD with ZainCash, and the
--          bill shows it paid by card at once.
-- SAFE:    New functions; get_my_bill gives two more keys and keeps every old one. The new column is empty and NULL is
--          allowed; customer_online_payment has no row anywhere yet (0295 made it and nothing wrote it).
-- MATCHES: sql/tables/customer_online_payment.sql, sql/rpc/start_online_payment.sql, my_online_payment.sql,
--          set_online_payment_ref.sql, finish_online_payment.sql, get_my_bill.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE
-- TESTS:   sql_test/attack/92_pay_online.sql

ALTER TABLE public.customer_online_payment ADD COLUMN request_key uuid NULL;
ALTER TABLE public.customer_online_payment ADD CONSTRAINT customer_online_payment_request_key UNIQUE (id_customer, request_key);

-- rpc/start_online_payment.sql
CREATE FUNCTION public.start_online_payment(p_request_key uuid, p_id_business bigint, p_choice text, p_amount numeric)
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
   WHERE id_business = p_id_business AND provider = 'zaincash' AND is_enabled;
  IF v_gateway IS NULL THEN
    PERFORM public.fn_raise('PAYMENTS_OFF', 'this place does not take payments online', 'business_payment_gateway', p_id_business);
  END IF;
  SELECT id INTO v_currency FROM public.currency WHERE id_business = p_id_business AND is_base AND code = 'IQD';
  IF v_currency IS NULL THEN
    PERFORM public.fn_raise('GATEWAY_CURRENCY', 'ZainCash takes Iraqi dinars only', 'currency', p_id_business);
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
ALTER FUNCTION public.start_online_payment(uuid, bigint, text, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric) TO authenticated;

-- rpc/my_online_payment.sql
CREATE FUNCTION public.my_online_payment(p_id_business bigint, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v jsonb;
BEGIN
  v_me := public.fn_customer_login();
  SELECT pg_catalog.jsonb_build_object('id', id, 'status', status, 'provider_ref', provider_ref, 'amount', amount) INTO v
    FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id AND id_customer = v_me;
  IF v IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment of yours', 'customer_online_payment', p_id);
  END IF;
  RETURN v;
END
$$;
ALTER FUNCTION public.my_online_payment(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.my_online_payment(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.my_online_payment(bigint, bigint) TO authenticated;

-- rpc/set_online_payment_ref.sql
CREATE FUNCTION public.set_online_payment_ref(p_id_business bigint, p_id bigint, p_ref text)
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
  SELECT status, provider_ref INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' OR p.provider_ref IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this try already has ZainCash''s id or is finished', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET provider_ref = p_ref, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
END
$$;
ALTER FUNCTION public.set_online_payment_ref(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) TO fasolya_payments;

-- rpc/finish_online_payment.sql
CREATE FUNCTION public.finish_online_payment(p_id_business bigint, p_id bigint, p_paid boolean, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record; v_mode text; v_take jsonb; v_tx bigint;
BEGIN
  IF p_paid IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether ZainCash took the money', 'customer_online_payment', p_id);
  END IF;
  SELECT * INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' THEN
    RETURN pg_catalog.jsonb_build_object('status', p.status, 'id_reservation_transaction', p.id_reservation_transaction);
  END IF;
  IF NOT p_paid THEN
    UPDATE public.customer_online_payment SET status = 'failed', failure_reason = pg_catalog.left(COALESCE(p_reason, 'refused'), 500),
      updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
    RETURN pg_catalog.jsonb_build_object('status', 'failed', 'id_reservation_transaction', NULL);
  END IF;
  IF p.provider_ref IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a paid try has ZainCash''s id', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET status = 'paid', paid_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id;
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  IF v_mode = 'cloud' THEN
    BEGIN
      v_take := public.fn_take_payment(p_id_business, NULL, p.id_reservation, p.amount, p.id_currency, 'card', 0, NULL, 0, false,
        'ZainCash', NULL);
      v_tx := (v_take ->> 'payment')::bigint;
      UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
    EXCEPTION WHEN OTHERS THEN
      v_tx := NULL;   -- the bill closed or was paid meanwhile: the payment stays paid, for staff to settle
    END;
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'paid', 'id_reservation_transaction', v_tx);
END
$$;
ALTER FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) TO fasolya_payments;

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
           'pay_online', EXISTS (SELECT 1 FROM public.business_payment_gateway g WHERE g.id_business = r.id_business AND g.provider = 'zaincash' AND g.is_enabled)
             AND EXISTS (SELECT 1 FROM public.currency c WHERE c.id_business = r.id_business AND c.is_base AND c.code = 'IQD'),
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
