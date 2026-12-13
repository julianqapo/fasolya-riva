-- 0303_late_online_payments
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 10: an online payment paid after its bill was closed is on no bill; Corrections
--          lists it under "Paid online, not on a bill" (list_late_online_payments; a hybrid shop PC asks through
--          list_late_online_payments_server) until staff give it back (give_back_online_payment; hybrid:
--          give_back_online_payment_server), in cash from the drawer or through the provider's own app; given back, it is
--          'refunded'. A table rule keeps a payment on a bill from being given back this way. And finish_online_payment keeps
--          a payment paid with no bill row only when the bill was closed (BILL_CLOSED); any other failure undoes the call, so
--          the try stays waiting and the sweep and the customer's return ask again.
-- WHY:     The money of a payment that came after its bill closed was in the business's ZainCash, FastPay or Qi Card account
--          but on no bill, and nobody was shown it; and any database error hid a payment the same way. Example: the cashier
--          closes table 4 with cash while Sara pays 18,000 IQD with ZainCash; Sara is never given her money back (owner,
--          2026-12-13: fix "money that can't go on the bill is hidden"; the list on Corrections, "ask how", "wait and try
--          again").
-- SAFE:    The new CHECK is NOT VALID (SAFE CONSTRAINT RULE), and no saved row breaks it: no payment was ever 'refunded'.
--          New functions, and a narrower catch: nothing saved changes. Cloud only: the table is cloud only.
-- MATCHES: sql/tables/customer_online_payment.sql; sql/rpc/finish_online_payment.sql; sql/rpc/fn_late_online_payments.sql;
--          sql/rpc/list_late_online_payments.sql; sql/rpc/list_late_online_payments_server.sql;
--          sql/rpc/fn_give_back_online_payment.sql; sql/rpc/give_back_online_payment.sql;
--          sql/rpc/give_back_online_payment_server.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE

ALTER TABLE public.customer_online_payment
  ADD CONSTRAINT customer_online_payment_given_back_check CHECK (status <> 'refunded' OR id_reservation_transaction IS NULL) NOT VALID;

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
  IF v_mode = 'cloud' THEN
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

-- rpc/fn_late_online_payments.sql
CREATE FUNCTION public.fn_late_online_payments(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'id_currency', p.id_currency,
           'provider', g.provider, 'paid_at', p.paid_at, 'id_reservation', p.id_reservation, 'order_type', r.order_type,
           'place_number', pl.number, 'nickname', c.nickname) ORDER BY p.paid_at DESC, p.id DESC), '[]'::jsonb)
    FROM public.customer_online_payment p
    JOIN public.business b ON b.id = p.id_business
    JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
    JOIN public.reservation r ON r.id_business = p.id_business AND r.id = p.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
    LEFT JOIN public.customer c ON c.id = p.id_customer
   WHERE p.id_business = p_id_business AND p.status = 'paid' AND p.id_reservation_transaction IS NULL
     AND (p.taken_at IS NOT NULL OR b.sync_type = 'cloud')
$$;
ALTER FUNCTION public.fn_late_online_payments(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_late_online_payments(bigint) FROM PUBLIC;

-- rpc/list_late_online_payments.sql
CREATE FUNCTION public.list_late_online_payments()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  RETURN public.fn_late_online_payments(l.o_id_business);
END
$$;
ALTER FUNCTION public.list_late_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_late_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_late_online_payments() TO authenticated;

-- rpc/list_late_online_payments_server.sql
CREATE FUNCTION public.list_late_online_payments_server()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  RETURN public.fn_late_online_payments(v_biz);
END
$$;
ALTER FUNCTION public.list_late_online_payments_server() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_late_online_payments_server() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_late_online_payments_server() TO authenticated;

-- rpc/fn_give_back_online_payment.sql
CREATE FUNCTION public.fn_give_back_online_payment(p_id_business bigint, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE p record; v_mode text;
BEGIN
  SELECT * INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status = 'refunded' THEN
    PERFORM public.fn_raise('PAYMENT_ALREADY_GIVEN_BACK', 'this online payment was already given back', 'customer_online_payment', p_id);
  END IF;
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  IF p.status <> 'paid' OR p.id_reservation_transaction IS NOT NULL OR (p.taken_at IS NULL AND v_mode <> 'cloud') THEN
    PERFORM public.fn_raise('PAYMENT_NOT_LATE', 'only a paid online payment that is on no bill is given back', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET status = 'refunded', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id;
  RETURN pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'id_currency', p.id_currency,
    'provider', (SELECT g.provider FROM public.business_payment_gateway g WHERE g.id_business = p_id_business AND g.id = p.id_business_payment_gateway));
END
$$;
ALTER FUNCTION public.fn_give_back_online_payment(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_give_back_online_payment(bigint, bigint) FROM PUBLIC;

-- rpc/give_back_online_payment.sql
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

-- rpc/give_back_online_payment_server.sql
CREATE FUNCTION public.give_back_online_payment_server(p_request_key uuid, p_id_online_payment bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_prev jsonb;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  IF p_id_online_payment IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which payment', 'customer_online_payment', NULL);
  END IF;
  v_prev := public.fn_request_key_begin(v_biz, p_request_key, 'give_back_online_payment_server',
    pg_catalog.jsonb_build_object('p', p_id_online_payment));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  PERFORM public.fn_give_back_online_payment(v_biz, p_id_online_payment);
  RETURN public.fn_request_key_finish(v_biz, p_request_key, pg_catalog.jsonb_build_object('id', p_id_online_payment));
END
$$;
ALTER FUNCTION public.give_back_online_payment_server(uuid, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.give_back_online_payment_server(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.give_back_online_payment_server(uuid, bigint) TO authenticated;
