-- finish_online_payment(p_id_business bigint, p_id bigint, p_paid boolean, p_reason text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 6: a cloud function asked the provider (ZainCash, FastPay or Qi Card) about a
--            try (never trusting the customer's return to the app) and records the answer. Paid: the try is marked paid, and on a
--            business that works on the cloud its bill gets the payment at once, as a card payment with no staff member
--            (fn_take_payment, owner 2026-12-13: "it should be card"), its note naming the provider and the try ("Qi Card ·
--            online payment 812", 0302: every payment was noted "ZainCash" before, so a Qi Card payment was looked for in
--            ZainCash's statement); a business on its shop PC gets it when its shop PC takes it (list_online_payments,
--            apply_online_payment, mark_online_payments_taken, 0300), with the same note. Failed (the provider refused it, or
--            it expired): marked failed with the provider's reason. Asked again about
--            a try already finished, it changes nothing and answers what it is (two returns, or a return and a later check).
--            A debt's payment (id_business_customer set, point 12, 0319) goes on that debt as a debt payment
--            (fn_take_online_debt_payment), never on the bill; when less is still owed than it paid (the cashier took cash for
--            it meanwhile), it is recorded on the debt's reservation as type = 'overpayment' (0425, 0428) so staff return it
--            via refund_overpayment (list_overpaid_bills).
--            When the bill was closed meanwhile (BILL_CLOSED), it is likewise recorded on reservation_transaction as
--            type = 'overpayment' (0425), keeping all reservation money on reservation_transaction. A bill paid by someone else meanwhile still takes it (a card payment is saved
--            whole: the bill shows it overpaid, and close_bill gives the extra back). Any other failure (a database error, a
--            lock that waited too long) undoes the whole call (0303), so the try stays waiting: the sweep and the customer's
--            return ask again, and the cloud function that called logs it for the developer (system_error_log).
--            Why not every failure kept paid with no bill row, as before 0303: it hid the money from everyone. Example: a
--            moment's database error left Sara's 18,000 on no bill while table 4 stayed open, and nobody saw it.
-- INPUTS:    p_id_business   the business (from the try the customer named, or from list_waiting_online_payments)
--            p_id            the try
--            p_paid          the provider's answer: true paid (SUCCESS), false failed (FAILED, EXPIRED, cancelled)
--            p_reason        the provider's words (its status), or NULL
-- OUTPUT:    {"status", "id_reservation_transaction", "overpaid": true when a paid try landed as an overpayment (0435)}
-- TABLES:    customer_online_payment (lock, update), business, business_payment_gateway (read), reservation_transaction (insert,
--            through fn_take_payment, or fn_take_online_debt_payment for a debt), business_customer (lock, a debt's)
-- LOCKS:     the business lock (pg_advisory_xact_lock, 0407), then the try (FOR UPDATE), then the bill (fn_take_payment), and
--            for a debt the bill, then its customer (fn_take_online_debt_payment)
-- CHECKS:    the try exists in that business (NOT_FOUND); an answer (INVALID_VALUE)
-- RECORD:    the try's status and paid_at; the bill's payment row
-- CALLED BY: cloud/functions/payment-gateway (action "confirm": only the provider's answer, owner 2026-12-15) and cloud/functions/payment-sweep
--            (only paid answers, 0302), as the role fasolya_payments
-- ACCESS:    granted only to fasolya_payments, never to logins (a login could mark its own try paid). SECURITY DEFINER,
--            SET search_path = ''.
-- ERRORS:    NOT_FOUND, INVALID_VALUE; any of fn_take_payment's but BILL_CLOSED (the call is undone, the try stays waiting)

CREATE FUNCTION public.finish_online_payment(p_id_business bigint, p_id bigint, p_paid boolean, p_reason text)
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
