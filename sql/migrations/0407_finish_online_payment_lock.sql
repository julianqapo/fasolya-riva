-- 0407_finish_online_payment_lock
--
-- RUNS ON: cloud
-- WHAT:    finish_online_payment acquires the business advisory lock (pg_advisory_xact_lock(p_id_business)) before locking
--          customer_online_payment, matching every other bill and debt writer (LOCK BEFORE READ RULE). No table, input or grant
--          changes.
-- WHY:     Before this migration, finish_online_payment locked customer_online_payment and then reservation (inside
--          fn_take_payment / fn_take_online_debt_payment) before hitting pg_advisory_xact_lock(id_business) inside
--          trg_reservation_transaction_block_on_lockdown. Concurrent close_bill / record_payment / record_debt_payment
--          (which acquire pg_advisory_xact_lock first, then reservation) could deadlock with 40P01, and
--          switch_step('freeze_for_hybrid') could race with finish_online_payment's read of business.sync_type
--          (review, 2026-12-23).
-- SAFE:    Replaces one cloud-only function with the same signature and grant (fasolya_payments only). Keeps the total
--          lock order: business lock -> customer_online_payment -> reservation -> business_customer.
-- MATCHES: sql/rpc/finish_online_payment.sql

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
