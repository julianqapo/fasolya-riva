-- 0319_online_debt_payment_cloud.sql
--
-- RUNS ON:  cloud
-- WHAT:     a customer pays a debt a place put on their app account online (ONLINE PAYMENT GATEWAY RULE point 12):
--           customer_online_payment.id_business_customer (the debt's customer; empty for a bill's payment), start_debt_payment
--           (the try, from the app's Debts: all still owed or a part, a confirmed debt only), finish_online_payment (a paid debt
--           try goes on that debt, fn_take_online_debt_payment, 0318), list_online_payments (the shop PC learns the debt's
--           customer) and list_my_debts (the ways the place takes online payments, for the app's Pay).
-- WHY:      owner, 2026-12-13: "the customer should be able to make an online payment to the selected debt, and it will
--           automatically deduct from the debt". Example: Ahmed owes Riva 20,000 from Saturday; on Tuesday he pays it from the
--           app with ZainCash, and his debt is 0 without going back to the restaurant.
-- SAFE:     one new nullable column with a NOT VALID foreign key (SAFE CONSTRAINT RULE: no row has it yet), one new function, three
--           replaced (their outputs only gain a field). A shop PC on an older program takes a debt's payment as a bill's: its
--           bill is closed, so it reaches no row and Corrections lists it for staff to give back; nothing is lost.
-- MATCHES:  sql/tables/customer_online_payment.sql, sql/rpc/start_debt_payment.sql, sql/rpc/finish_online_payment.sql,
--           sql/rpc/list_online_payments.sql, sql/rpc/list_my_debts.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 12

ALTER TABLE public.customer_online_payment ADD COLUMN id_business_customer bigint NULL;
ALTER TABLE public.customer_online_payment ADD CONSTRAINT customer_online_payment_business_customer_fkey
  FOREIGN KEY (id_business, id_business_customer) REFERENCES public.business_customer (id_business, id) ON DELETE RESTRICT NOT VALID;

-- rpc/start_debt_payment.sql
CREATE FUNCTION public.start_debt_payment(p_request_key uuid, p_id_business bigint, p_id_debt bigint, p_amount numeric DEFAULT NULL,
                                          p_provider text DEFAULT 'zaincash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_first jsonb; d record; b record; v_status text; v_gateway bigint; v_currency bigint; v_waiting numeric;
  v_left numeric; v_amount numeric; v_id bigint;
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
       OR (b.sync_type = 'hybrid' AND p.status = 'paid' AND p.taken_at IS NULL)
       OR (b.sync_type = 'hybrid' AND p.status = 'paid' AND p.id_reservation_transaction IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction t
                            WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction)));
  v_left := pg_catalog.floor(public.fn_bill_open_debt(p_id_business, d.id_reservation, d.id_business_customer) - v_waiting);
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
    IF p_amount <> pg_catalog.trunc(p_amount) THEN
      PERFORM public.fn_raise('AMOUNT_DECIMALS', 'Iraqi dinars have no decimals', 'customer_online_payment', NULL);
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

-- rpc/finish_online_payment.sql
CREATE OR REPLACE FUNCTION public.finish_online_payment(p_id_business bigint, p_id bigint, p_paid boolean, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record; v_mode text; v_take jsonb; v_tx bigint; v_d text;
BEGIN
  IF p_paid IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether the provider took the money', 'customer_online_payment', p_id);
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
    PERFORM public.fn_raise('INVALID_VALUE', 'a paid try has the provider''s id', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET status = 'paid', paid_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id;
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  IF v_mode = 'cloud' AND p.id_business_customer IS NOT NULL THEN
    -- a debt's payment (point 12, 0319): on that debt, or on no row when less is still owed than it paid (Corrections)
    v_tx := public.fn_take_online_debt_payment(p_id_business, p.id_reservation, p.id_business_customer, p.amount, p.id_currency,
      (SELECT CASE g.provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END
         FROM public.business_payment_gateway g WHERE g.id_business = p_id_business AND g.id = p.id_business_payment_gateway)
        || ' · online payment ' || p.id);
    UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
  ELSIF v_mode = 'cloud' THEN
    BEGIN
      v_take := public.fn_take_payment(p_id_business, NULL, p.id_reservation, p.amount, p.id_currency, 'card', 0, NULL, 0, false,
        (SELECT CASE g.provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END
           FROM public.business_payment_gateway g WHERE g.id_business = p_id_business AND g.id = p.id_business_payment_gateway)
          || ' · online payment ' || p.id, NULL);
      v_tx := (v_take ->> 'payment')::bigint;
      UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
    EXCEPTION WHEN check_violation THEN
      -- only a closed bill keeps the payment paid with no bill row, for staff to give back (Corrections, 0303); anything
      -- else undoes the whole call, so the try stays waiting and is asked again
      GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
      IF COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, '') <> 'BILL_CLOSED' THEN RAISE; END IF;
      v_tx := NULL;
    END;
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'paid', 'id_reservation_transaction', v_tx);
END
$$;
ALTER FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) TO fasolya_payments;

-- rpc/list_online_payments.sql
CREATE OR REPLACE FUNCTION public.list_online_payments()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v jsonb;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    RETURN '[]'::jsonb;
  END IF;
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', x.id, 'id_reservation', x.id_reservation,
           'amount', x.amount, 'id_currency', x.id_currency, 'provider', x.provider, 'id_business_customer', x.id_business_customer)
           ORDER BY x.paid_at, x.id), '[]'::jsonb) INTO v
    FROM (SELECT p.id, p.id_reservation, p.amount, p.id_currency, g.provider, p.paid_at, p.id_business_customer
            FROM public.customer_online_payment p
            JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
           WHERE p.id_business = v_biz AND p.status = 'paid' AND p.id_reservation_transaction IS NULL AND p.taken_at IS NULL
           ORDER BY p.paid_at, p.id LIMIT 200) x;
  RETURN v;
END
$$;
ALTER FUNCTION public.list_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_online_payments() TO authenticated;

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
     WHERE d.id_customer = v_me AND d.created_at >= public.fn_rls_customer_since()), '[]'::jsonb);   -- only this account's (0082)
END
$$;
ALTER FUNCTION public.list_my_debts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debts() TO authenticated;
