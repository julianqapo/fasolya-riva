-- 0428_debt_overpayment_customer_check_cloud
--
-- RUNS ON: cloud
-- WHAT:    finish_online_payment verifies business_customer exists before falling back to an 'overpayment' row on a
--          paid-off debt, and includes the customer's name in the overpayment note.
-- WHY:     Ensures a missing business_customer never creates a stray overpayment row, and lets staff immediately see
--          whose debt was paid twice in Corrections (matching 0321).
-- SAFE:    Replaces finish_online_payment with unchanged signature.
-- MATCHES: sql/rpc/finish_online_payment.sql

-- rpc/finish_online_payment.sql
CREATE OR REPLACE FUNCTION public.finish_online_payment(p_id_business bigint, p_id bigint, p_paid boolean, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record; v_mode text; v_take jsonb; v_tx bigint; v_d text; v_note text; v_cname text;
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
    v_note := (SELECT CASE g.provider WHEN 'zaincash' THEN 'ZainCash' WHEN 'fastpay' THEN 'FastPay' WHEN 'qicard' THEN 'Qi Card' END
                 FROM public.business_payment_gateway g WHERE g.id_business = p_id_business AND g.id = p.id_business_payment_gateway)
              || ' · online payment ' || p.id;
    IF p.id_business_customer IS NOT NULL THEN
      -- a debt's payment (point 12, 0319): on that debt, or as an 'overpayment' on the debt's bill when less is still owed (0425)
      v_tx := public.fn_take_online_debt_payment(p_id_business, p.id_reservation, p.id_business_customer, p.amount, p.id_currency, v_note);
      IF v_tx IS NULL THEN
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
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
          amount, amount_in_base_currency, id_staff, note)
        VALUES (p_id_business, p.id_reservation, p.id_currency, 1, 'overpayment', 'card', p.amount, 0, NULL, v_note)
        RETURNING id INTO v_tx;
        UPDATE public.customer_online_payment SET id_reservation_transaction = v_tx WHERE id_business = p_id_business AND id = p_id;
      END;
    END IF;
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'paid', 'id_reservation_transaction', v_tx);
END
$$;
ALTER FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.finish_online_payment(bigint, bigint, boolean, text) TO fasolya_payments;
