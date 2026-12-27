-- 0432_cancelled_debt_hidden_customer
--
-- RUNS ON: cloud
-- WHAT:    Excludes reversed/moved debt rows (id_reversed_transaction = t.id, e.g. moved to another customer via
--          correct_transaction or cancelled via cancel_transaction) from the customer-facing debt functions:
--          list_my_debts, list_my_visits, answer_debt and start_debt_payment.
-- WHY:     debt_confirmation is append-only (SOFT-DELETE RULE), so when a mistaken debt on an app customer was moved to
--          another customer or cancelled, the original debt_confirmation row stayed and list_my_debts / list_my_visits
--          still showed that cancelled debt (and answer_debt / start_debt_payment still accepted it).
-- SAFE:    Replaces four cloud-only RPCs with unchanged signatures; no tables or saved rows change. Real debts (open,
--          paid, forgiven, or reduced by bill refunds) have no reversal row and behave identically.
-- MATCHES: sql/rpc/list_my_debts.sql; sql/rpc/list_my_visits.sql; sql/rpc/answer_debt.sql; sql/rpc/start_debt_payment.sql;
--          sql/RULES.md DEBT CONFIRMATION RULE

-- rpc/list_my_debts.sql
CREATE OR REPLACE FUNCTION public.list_my_debts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'id_business', d.id_business, 'business_name', b.name,
             'id_reservation', t.id_reservation, 'amount', t.amount_in_base_currency,
             'still_owed', public.fn_bill_open_debt(t.id_business, t.id_reservation, t.id_business_customer),
             'currency', pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol), 'status', d.status, 'created_at', d.created_at, 'answered_at', d.answered_at,
             'pay_methods', CASE WHEN c.code = 'IQD' THEN (SELECT COALESCE(pg_catalog.jsonb_agg(g.provider ORDER BY g.provider DESC), '[]'::jsonb)
               FROM public.business_payment_gateway g WHERE g.id_business = d.id_business AND g.is_enabled) ELSE '[]'::jsonb END)
             ORDER BY d.created_at DESC, d.id DESC)
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
      JOIN public.business b ON b.id = d.id_business
      JOIN public.currency c ON c.id_business = d.id_business AND c.is_base
     WHERE d.id_customer = v_me AND d.created_at >= public.fn_rls_customer_since()
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                        WHERE x.id_business = t.id_business AND x.id_reversed_transaction = t.id)), '[]'::jsonb);   -- only this account's (0082), active debts only (0432)
END
$$;
ALTER FUNCTION public.list_my_debts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debts() TO authenticated;

-- rpc/list_my_visits.sql
CREATE OR REPLACE FUNCTION public.list_my_visits(p_offset integer, p_status text DEFAULT 'all', p_from date DEFAULT NULL, p_to date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_since timestamptz; v_out jsonb;
BEGIN
  v_me := public.fn_customer_login();
  IF COALESCE(p_offset, -1) NOT BETWEEN 0 AND 10000 OR p_status IS NULL OR p_status NOT IN ('all', 'paid', 'unpaid') OR p_from > p_to THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an offset of 0 to 10,000, a known status, days in order', NULL, NULL);
  END IF;
  v_since := public.fn_rls_customer_since();

  WITH mine AS (   -- every bill this customer was on, once
    SELECT id_business, id_reservation FROM public.join_table WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.reservation_order WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.customer_order_tracking WHERE id_customer = v_me
  ), debts AS (   -- this customer's own debts on those bills, never another guest's
    SELECT t.id_business, t.id_reservation, SUM(t.amount_in_base_currency) AS my_debt,
           MAX(public.fn_bill_open_debt(t.id_business, t.id_reservation, t.id_business_customer)) AS my_owed
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
     WHERE d.id_customer = v_me AND d.status <> 'denied' AND d.created_at >= v_since
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                        WHERE x.id_business = t.id_business AND x.id_reversed_transaction = t.id)
     GROUP BY t.id_business, t.id_reservation
  ), closed AS (
    SELECT r.*, COALESCE(x.my_debt, 0) AS my_debt, COALESCE(x.my_owed, 0) AS my_owed,
           pg_catalog.row_number() OVER (ORDER BY r.discharged_at DESC, r.id_business, r.id) AS n
      FROM mine m JOIN public.reservation r ON r.id_business = m.id_business AND r.id = m.id_reservation
      JOIN public.business bz ON bz.id = r.id_business
      LEFT JOIN debts x ON x.id_business = r.id_business AND x.id_reservation = r.id
     WHERE r.is_discharged AND r.created_at >= v_since
       AND (p_status = 'all' OR (p_status = 'unpaid') = (COALESCE(x.my_owed, 0) > 0))
       AND (p_from IS NULL OR r.discharged_at >= p_from::timestamp AT TIME ZONE bz.timezone)
       AND (p_to IS NULL OR r.discharged_at < (p_to + 1)::timestamp AT TIME ZONE bz.timezone)
  )
  SELECT pg_catalog.jsonb_build_object(
    'visits', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', b.id, 'slug', b.organization_slug, 'name', b.name,
       'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol)
                      FROM public.currency c WHERE c.id_business = b.id AND c.is_base),
       'id_reservation', v.id, 'closed_at', v.discharged_at, 'order_type', v.order_type, 'final_total', v.final_total,
       'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = v.id_business AND pl.id = v.id_place),
       'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell))
          FROM (SELECT id_product, price_sell, SUM(quantity) q FROM public.reservation_order
                 WHERE id_business = v.id_business AND id_reservation = v.id AND NOT is_deleted GROUP BY id_product, price_sell) x
          JOIN public.product p ON p.id_business = v.id_business AND p.id = x.id_product), '[]'::jsonb),
       'my_debt', v.my_debt, 'my_owed', v.my_owed) ORDER BY v.n)
       FROM closed v JOIN public.business b ON b.id = v.id_business WHERE v.n > p_offset AND v.n <= p_offset + 20), '[]'::jsonb),
    'has_more', EXISTS (SELECT 1 FROM closed WHERE n > p_offset + 20))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_my_visits(integer, text, date, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_visits(integer, text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_visits(integer, text, date, date) TO authenticated;

-- rpc/answer_debt.sql
CREATE OR REPLACE FUNCTION public.answer_debt(p_id_business bigint, p_id_debt_confirmation bigint, p_confirm boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_status text; v_tx bigint; v_new text;
BEGIN
  v_me := public.fn_customer_login();
  IF p_confirm IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'confirm or deny', 'debt_confirmation', p_id_debt_confirmation); END IF;
  SELECT status, id_reservation_transaction INTO v_status, v_tx FROM public.debt_confirmation
   WHERE id_business = p_id_business AND id = p_id_debt_confirmation AND id_customer = v_me
     AND created_at >= public.fn_rls_customer_since() FOR UPDATE;   -- an old account's debt is not this account's (0082)
  IF NOT FOUND OR EXISTS (SELECT 1 FROM public.reservation_transaction x
                           WHERE x.id_business = p_id_business AND x.id_reversed_transaction = v_tx) THEN
    PERFORM public.fn_raise('NOT_FOUND', 'debt not found', 'debt_confirmation', p_id_debt_confirmation);
  END IF;
  v_new := CASE WHEN p_confirm THEN 'confirmed' ELSE 'denied' END;
  IF v_status = 'pending' THEN
    UPDATE public.debt_confirmation SET status = v_new, answered_at = pg_catalog.now()
     WHERE id_business = p_id_business AND id = p_id_debt_confirmation;
  ELSIF v_status <> v_new THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', 'you already answered this debt', 'debt_confirmation', p_id_debt_confirmation);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_confirmation, 'status', v_new);
END
$$;
ALTER FUNCTION public.answer_debt(bigint, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.answer_debt(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.answer_debt(bigint, bigint, boolean) TO authenticated;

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
