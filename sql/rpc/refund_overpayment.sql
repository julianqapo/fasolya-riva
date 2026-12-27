-- refund_overpayment(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_refund_way public.payment_method,
--   p_note text, p_refund_id_currency bigint DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Returns an overpayment recorded on a reservation (type = 'overpayment', e.g. a late online payment that arrived
--            after the bill closed or after a debt was already paid, 0424) directly on reservation_transaction, even when
--            the reservation is closed. Cash returns lower business_summary.balance automatically; card/transfer returns
--            (e.g. sent back in ZainCash/FastPay/Qi Card) leave the cash drawer untouched. Never changes reservation.paid
--            or sales reports, and runs 100% locally on a hybrid shop PC with no cloud relay required.
-- INPUTS:    p_request_key; the reservation; amount in base currency (> 0, at most the unreturned overpayment balance);
--            how it is returned ('cash', 'card', 'transfer'); a note; optional currency it is handed over in (NULL = base)
-- OUTPUT:    {"id": the new reservation_transaction row, "refund_money": {"amount", "id_currency"}}
-- TABLES:    request_key, reservation (lock), currency (read), reservation_transaction (read, insert), log
-- LOCKS:     business lock and staff row, request_key; the reservation FOR UPDATE
-- CHECKS:    permission 'corrections'; amount > 0 (NEGATIVE_VALUE, fn_check_amount); method given (INVALID_VALUE);
--            note given (NOTE_REQUIRED); reservation in this business (NOT_FOUND); amount <= unreturned overpayment
--            (REFUND_MORE_THAN_PAID; also enforced by trg_reservation_transaction_refund_cap); active currency (NOT_FOUND);
--            rate set (RATE_MISSING); cash in drawer (INSUFFICIENT_FUNDS, by trigger)
-- CALLED BY: staff app: Corrections (shared/services/supabase/corrections.ts)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NEGATIVE_VALUE, INVALID_VALUE, NOTE_REQUIRED, NOT_FOUND,
--            REFUND_MORE_THAN_PAID, RATE_MISSING, INSUFFICIENT_FUNDS, AMOUNT_DECIMALS, NUMBER_TOO_BIG

CREATE FUNCTION public.refund_overpayment(p_request_key uuid, p_id_reservation bigint, p_amount numeric,
  p_refund_way public.payment_method, p_note text, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; v_overpaid numeric; v_cur bigint; v_base boolean; v_rate numeric; v_amt numeric; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'refund_overpayment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'w', p_refund_way, 'c', p_refund_id_currency));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'reservation', p_id_reservation);
  END IF;
  IF p_refund_way IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how the money goes back', 'reservation', p_id_reservation);
  END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a refund needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  SELECT COALESCE(SUM(amount_in_base_currency), 0) INTO v_overpaid
    FROM public.reservation_transaction
   WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation AND type = 'overpayment';
  IF p_amount > v_overpaid THEN
    PERFORM public.fn_raise('REFUND_MORE_THAN_PAID',
      pg_catalog.format('bill %s: %s exceeds unreturned overpayment %s', p_id_reservation, p_amount, GREATEST(v_overpaid, 0)),
      'reservation', p_id_reservation);
  END IF;

  SELECT id, is_base INTO v_cur, v_base FROM public.currency
   WHERE id_business = l.o_id_business AND is_active AND (id = p_refund_id_currency OR (p_refund_id_currency IS NULL AND is_base));
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_refund_id_currency), 'currency', p_refund_id_currency);
  END IF;
  IF v_base THEN
    v_amt := p_amount;
  ELSE
    v_rate := public.fn_current_rate(l.o_id_business, v_cur);
    -- 0430: a 1:1 currency (rate = 1) keeps exact p_amount, matching fn_take_payment and fill_base which skip snapping at rate = 1
    IF v_rate = 1 THEN
      v_amt := p_amount;
    ELSE
      v_amt := GREATEST(pg_catalog.ceil(pg_catalog.round(p_amount / v_rate, 8) * 100) / 100, 0.01);
      WHILE public.fn_to_base(v_amt, v_rate) < p_amount LOOP v_amt := v_amt + 0.01; END LOOP;
      WHILE v_amt > 0.01 AND public.fn_to_base(v_amt, v_rate) > p_amount
            AND public.fn_to_base(v_amt - 0.01, v_rate) >= p_amount LOOP
        v_amt := v_amt - 0.01;
      END LOOP;
    END IF;
  END IF;

  PERFORM pg_catalog.set_config('app.refund_base', p_amount::text, true);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, v_cur, 1, 'overpayment', p_refund_way, -v_amt, 0, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM pg_catalog.set_config('app.refund_base', '', true);

  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_reservation', p_id_reservation, 'type', 'overpayment', 'amount', -v_amt, 'id_currency', v_cur,
    'payment_method', p_refund_way, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object(
    'id', v_id, 'refund_money', pg_catalog.jsonb_build_object('amount', v_amt, 'id_currency', v_cur)));
END
$$;
ALTER FUNCTION public.refund_overpayment(uuid, bigint, numeric, public.payment_method, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.refund_overpayment(uuid, bigint, numeric, public.payment_method, text, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.refund_overpayment(uuid, bigint, numeric, public.payment_method, text, bigint) TO authenticated;
