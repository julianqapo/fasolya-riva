-- 0430_refund_one_to_one_currency
--
-- RUNS ON: both
-- WHAT:    fn_refund_money and refund_overpayment keep the exact base amount when the chosen foreign currency has
--          exchange_rate = 1, matching fn_take_payment (0417) and fn_reservation_transaction_fill_base (which skips
--          app.refund_base snapping when exchange_rate = 1).
-- WHY:     Previously, both functions skipped cent-rounding only when is_base = true, not when rate = 1. For a 1:1
--          non-base currency (e.g. USDT at rate 1 with base USD) and a 3-decimal amount (e.g. 10.005), they rounded up
--          to 10.01, fill_base skipped snapping because exchange_rate = 1, and recorded -10.010 base — breaking closed-bill
--          refunds with BILL_UNPAID / REFUND_MORE_THAN_PAID and deducting 0.005 too much from overpayment balances.
-- SAFE:    Replaces fn_refund_money and refund_overpayment with unchanged signatures; no tables or saved rows change.
-- MATCHES: sql/rpc/fn_refund_money.sql; sql/rpc/refund_overpayment.sql; sql/RULES.md CENT STEP RULE, REFUND CURRENCY RULE

-- rpc/fn_refund_money.sql
CREATE OR REPLACE FUNCTION public.fn_refund_money(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_base numeric,
  p_method public.payment_method, p_id_currency bigint, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_cur bigint; v_base boolean; v_rate numeric; v_amount numeric;
BEGIN
  SELECT id, is_base INTO v_cur, v_base FROM public.currency
   WHERE id_business = p_id_business AND is_active AND (id = p_id_currency OR p_id_currency IS NULL AND is_base);
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  -- in another currency: the smallest amount in steps of 0.01 worth at least p_base (CENT STEP RULE, 0418, 0420: exact
  -- target / rate rounded to 8 decimals so 15-decimal rate rounding never adds a cent and strong-base refunds in weak
  -- currencies never underpay; step down by 0.01 when fn_to_base overshoots p_base and one cent less already rounds to p_base;
  -- 0430: a 1:1 currency (rate = 1) keeps exact p_base, matching fn_take_payment and fill_base which skip snapping at rate = 1)
  IF v_base THEN
    v_amount := p_base;
  ELSE
    v_rate := public.fn_current_rate(p_id_business, v_cur);
    IF v_rate = 1 THEN
      v_amount := p_base;
    ELSE
      v_amount := GREATEST(pg_catalog.ceil(pg_catalog.round(p_base / v_rate, 8) * 100) / 100, 0.01);
      WHILE public.fn_to_base(v_amount, v_rate) < p_base LOOP v_amount := v_amount + 0.01; END LOOP;
      WHILE v_amount > 0.01 AND public.fn_to_base(v_amount, v_rate) > p_base
            AND public.fn_to_base(v_amount - 0.01, v_rate) >= p_base LOOP
        v_amount := v_amount - 0.01;
      END LOOP;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.refund_base', p_base::text, true);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_staff, note)
  VALUES (p_id_business, p_id_reservation, v_cur, 1, 'refund', p_method, -v_amount, 0, p_id_staff, p_note);
  PERFORM pg_catalog.set_config('app.refund_base', '', true);
  RETURN pg_catalog.jsonb_build_object('amount', v_amount, 'id_currency', v_cur);
END
$$;
ALTER FUNCTION public.fn_refund_money(bigint, bigint, bigint, numeric, public.payment_method, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_refund_money(bigint, bigint, bigint, numeric, public.payment_method, bigint, text) FROM PUBLIC;

-- rpc/refund_overpayment.sql
CREATE OR REPLACE FUNCTION public.refund_overpayment(p_request_key uuid, p_id_reservation bigint, p_amount numeric,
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
