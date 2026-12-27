-- 0435_online_payment_ref_lock_and_overpaid_status.sql
-- RUNS ON: cloud
--
-- WHAT:    1. set_online_payment_ref acquires pg_advisory_xact_lock(p_id_business) before locking
--             customer_online_payment and reservation, matching finish_online_payment (0407) and switch_step.
--          2. finish_online_payment and my_online_payment include "overpaid" (boolean) in their JSON answer:
--             true when a paid try landed as an overpayment (bill already closed or debt already changed) or
--             reached no bill row after being handled, so the customer app warns the customer to ask staff to
--             return it instead of saying "Paid. It's on the bill." or "Paid. Your debt went down."
-- WHY:     Consistent lock ordering prevents 40P01 / NOWAIT races with switch_step and bill writers, and reporting
--          overpaid fixes the customer toast when a payment arrives too late (ONLINE PAYMENT GATEWAY RULE).
-- MATCHES: sql/rpc/set_online_payment_ref.sql, sql/rpc/finish_online_payment.sql, sql/rpc/my_online_payment.sql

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
  -- business lock first (0435): matches finish_online_payment (0407), bill writers and switch_step
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT status, provider_ref, created_at, id_reservation INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' OR p.provider_ref IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this try already has ZainCash''s id or is finished', 'customer_online_payment', p_id);
  END IF;
  -- the bill, after the try (0361): the table's guard counts its money under this lock
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p.id_reservation FOR UPDATE;
  IF NOT public.fn_online_payment_holds(NULL, p.created_at) THEN
    PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET provider_ref = p_ref, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
END
$$;
ALTER FUNCTION public.set_online_payment_ref(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) TO fasolya_payments;

-- rpc/finish_online_payment.sql
CREATE OR REPLACE FUNCTION public.finish_online_payment(p_id_business bigint, p_id bigint, p_paid boolean, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record; v_mode text; v_take jsonb; v_tx bigint; v_d text; v_note text; v_cname text; v_overpaid boolean := false;
BEGIN
  IF p_paid IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether the provider took the money', 'customer_online_payment', p_id);
  END IF;
  -- business lock first (0407): matches close_bill, record_payment, record_debt_payment and switch_step, preventing 40P01
  -- deadlocks and a race with freeze_for_hybrid
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT * INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' THEN
    v_overpaid := p.status = 'paid' AND (
      (p.id_reservation_transaction IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.reservation_transaction t
         WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction AND t.type = 'overpayment'))
      OR (p.id_reservation_transaction IS NULL AND (
        p.taken_at IS NOT NULL
        OR EXISTS (SELECT 1 FROM public.business b WHERE b.id = p.id_business AND b.sync_type = 'cloud')))
    );
    RETURN pg_catalog.jsonb_build_object('status', p.status, 'id_reservation_transaction', p.id_reservation_transaction, 'overpaid', v_overpaid);
  END IF;
  IF NOT p_paid THEN
    UPDATE public.customer_online_payment SET status = 'failed', failure_reason = pg_catalog.left(COALESCE(p_reason, 'refused'), 500),
      updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
    RETURN pg_catalog.jsonb_build_object('status', 'failed', 'id_reservation_transaction', NULL, 'overpaid', false);
  END IF;
  IF p.provider_ref IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a paid try has the provider''s id', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET status = 'paid', paid_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id;
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  IF v_mode = 'cloud' THEN
    v_note := (SELECT CASE g.provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END
                 FROM public.business_payment_gateway g WHERE g.id_business = p_id_business AND g.id = p.id_business_payment_gateway)
              || ' · online payment ' || p.id;
    IF p.id_business_customer IS NOT NULL THEN
      -- a debt's payment (point 12, 0319): on that debt, or as an 'overpayment' on the debt's bill when less is still owed (0425)
      v_tx := public.fn_take_online_debt_payment(p_id_business, p.id_reservation, p.id_business_customer, p.amount, p.id_currency, v_note);
      IF v_tx IS NULL THEN
        v_overpaid := true;
        PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p.id_reservation FOR UPDATE;
        IF FOUND THEN
          SELECT name INTO v_cname FROM public.business_customer WHERE id_business = p_id_business AND id = p.id_business_customer;
          IF FOUND THEN
            INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
              amount, amount_in_base_currency, id_staff, note)
            VALUES (p_id_business, p.id_reservation, p.id_currency, 1, 'overpayment', 'card', p.amount, 0, NULL,
              v_note || COALESCE(' · ' || v_cname, ''))
            RETURNING id INTO v_tx;
          END IF;
        END IF;
      END IF;
      UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
    ELSE
      BEGIN
        v_take := public.fn_take_payment(p_id_business, NULL, p.id_reservation, p.amount, p.id_currency, 'card', 0, NULL, 0, false, v_note, NULL);
        v_tx := (v_take ->> 'payment')::bigint;
        UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
      EXCEPTION WHEN check_violation THEN
        -- a closed bill records the late online payment directly on reservation_transaction as 'overpayment' (0425), so
        -- the entire audit trail stays on the reservation and staff return it via refund_overpayment
        GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
        IF COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, '') <> 'BILL_CLOSED' THEN RAISE; END IF;
        v_overpaid := true;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
          amount, amount_in_base_currency, id_staff, note)
        VALUES (p_id_business, p.id_reservation, p.id_currency, 1, 'overpayment', 'card', p.amount, 0, NULL, v_note)
        RETURNING id INTO v_tx;
        UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
      END;
    END IF;
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'paid', 'id_reservation_transaction', v_tx, 'overpaid', v_overpaid);
END
$$;
ALTER FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) TO fasolya_payments;

-- rpc/my_online_payment.sql
CREATE OR REPLACE FUNCTION public.my_online_payment(p_id_business bigint, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v jsonb;
BEGIN
  v_me := public.fn_customer_login();
  SELECT pg_catalog.jsonb_build_object(
           'id', p.id, 'status', p.status, 'provider_ref', p.provider_ref, 'amount', p.amount, 'provider', g.provider,
           'overpaid', (p.status = 'paid' AND (
             (p.id_reservation_transaction IS NOT NULL AND EXISTS (
               SELECT 1 FROM public.reservation_transaction t
                WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction AND t.type = 'overpayment'))
             OR (p.id_reservation_transaction IS NULL AND (
               p.taken_at IS NOT NULL
               OR EXISTS (SELECT 1 FROM public.business b WHERE b.id = p.id_business AND b.sync_type = 'cloud')))
           ))) INTO v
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
