-- 0232_payment_pays_for_a_share
--
-- RUNS ON: both
-- WHAT:    record_payment and fn_take_payment take what this money pays for (p_pay_for, last, DEFAULT NULL): with keep
--          the change, the part of the bill this money settles, in the base currency. The payment covers it (plus any
--          change given back) and the rest is the tip. Empty = all that is left, as before. More than is left now is
--          refused with BILL_CHANGED (another tablet paid meanwhile).
-- WHY:     Closing a bill with part of it on a debt or a write-off: 31,500 left, 10,000 on Omar's debt, Sara hands 25,000
--          cash for the other 21,500 and says keep the change. The database aimed at the whole 31,500, so it saved a
--          25,000 payment and no tip: the 3,500 tip vanished into the bill and the debt no longer fit.
-- SAFE:    The old inputs keep their names and places and the new one has a default, so an app on the version before
--          still pays (Going back). No table changes; no row is touched. fn_take_payment is internal (never granted).
-- MATCHES: sql/rpc/fn_take_payment.sql, sql/rpc/record_payment.sql; sql/RULES.md TIP RULE
DROP FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text);
DROP FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text);

-- rpc/fn_take_payment.sql
CREATE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount bigint,
  p_id_currency bigint, p_payment_method public.payment_method, p_change_amount bigint, p_change_id_currency bigint,
  p_tip_amount bigint, p_keep_change boolean, p_note text, p_pay_for bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  r public.reservation%ROWTYPE; v_pay bigint := p_amount; v_tip bigint := COALESCE(p_tip_amount, 0);
  v_change bigint := COALESCE(p_change_amount, 0); v_ccur bigint := COALESCE(p_change_id_currency, p_id_currency);
  v_left bigint; v_target bigint; v_cbase bigint := 0; v_rate numeric; v_pdec integer; v_bdec integer; v_cdec integer;
  v_pay_id bigint; v_change_id bigint; v_tip_id bigint;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR v_change < 0 OR v_tip < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0, change and tip 0 or more', 'reservation', p_id_reservation);
  END IF;
  -- NUMBER LIMIT RULE (0144): before any arithmetic on them
  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  PERFORM public.fn_check_amount(v_change, 'reservation', p_id_reservation);
  PERFORM public.fn_check_amount(v_tip, 'reservation', p_id_reservation);
  -- what this money pays for (0232): only to split keep the change, and above 0
  IF p_pay_for IS NOT NULL THEN
    IF NOT COALESCE(p_keep_change, false) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'what this money pays for goes only with keep the change', 'reservation', p_id_reservation);
    END IF;
    IF p_pay_for <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'what this money pays for must be more than 0', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(p_pay_for, 'reservation', p_id_reservation);
  END IF;
  -- keep the change goes with change given back (0229: "give 200 back, keep the rest"), never with a tip typed apart
  IF p_payment_method IS NULL OR (COALESCE(p_keep_change, false) AND v_tip > 0) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method, and either keep the change or type a tip', 'reservation', p_id_reservation);
  END IF;
  -- CHANGE GIVEN BACK RULE (0096): change is cash out of the drawer, so it is given only for cash handed over. A card or
  -- transfer is charged the exact amount. Why: "$100 by card, 116,000 IQD change" took cash out for a card never swiped.
  IF v_change > 0 AND p_payment_method <> 'cash' THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', 'change is given back only for a cash payment; charge the card the exact amount',
      'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  IF v_change > 0 THEN
    PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = v_ccur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', v_ccur), 'currency', v_ccur);
    END IF;
  END IF;
  SELECT ci.decimal_places, cb.decimal_places INTO v_pdec, v_bdec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = p_id_business AND ci.id = p_id_currency;
  -- change in another currency, in the base: the payment covers what is left plus it (the rounding cap aims there too)
  IF v_change > 0 AND v_ccur <> p_id_currency THEN
    SELECT decimal_places INTO v_cdec FROM public.currency WHERE id_business = p_id_business AND id = v_ccur;
    v_cbase := public.fn_to_base(v_change, public.fn_current_rate(p_id_business, v_ccur), v_cdec, v_bdec);
    -- change worth as much as the money handed over or more, both at the owner's rates, is refused (0230): the table's
    -- trg_reservation_transaction_change_cash holds it too. Why: "$1 cash, 100,000 IQD change" took cash from the drawer.
    IF v_cbase >= public.fn_to_base(p_amount, public.fn_current_rate(p_id_business, p_id_currency), v_pdec, v_bdec) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF COALESCE(p_keep_change, false) THEN
    v_left := r.final_total - r.paid;
    -- the part of the bill this money pays for (0232): the rest goes on a debt, a write-off or another payer. More than is
    -- left now means the cashier saw an older bill (another tablet paid meanwhile): refused, so the extra is never
    -- counted against the wrong amount. Example: 21,500 typed for Sara's share, but Omar paid 15,000 on the other tablet.
    IF p_pay_for IS NOT NULL THEN
      IF p_pay_for > v_left THEN
        PERFORM public.fn_raise('BILL_CHANGED', pg_catalog.format('only %s is left to pay now, not %s: look at the bill again', v_left, p_pay_for),
          'reservation', p_id_reservation);
      END IF;
      v_left := p_pay_for;
    END IF;
    IF v_left <= 0 THEN
      -- nothing left to pay: all of it is the tip, and no change comes out of a tip
      IF v_change > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'nothing is left to pay on this bill: give no change, the money is a tip', 'reservation', p_id_reservation);
      END IF;
      v_pay := 0; v_tip := p_amount;
    ELSE
      -- TIP RULE: the payment covers what is left plus the change given back (0229); the rest of what was handed over is the tip
      -- (change in the same currency is netted from the payment below, so here it is only taken off what was handed over)
      v_target := v_left + v_cbase;
      v_rate := public.fn_current_rate(p_id_business, p_id_currency);
      IF public.fn_to_base(p_amount - CASE WHEN v_ccur = p_id_currency THEN v_change ELSE 0 END, v_rate, v_pdec, v_bdec) > v_target THEN
        -- the smallest amount in this currency that covers the target; the rest is the tip
        v_pay := pg_catalog.ceil(v_target::numeric / (v_rate * pg_catalog.power(10::numeric, (v_bdec - v_pdec)::numeric)))::bigint;
        WHILE v_pay > 1 AND public.fn_to_base(v_pay - 1, v_rate, v_pdec, v_bdec) >= v_target LOOP v_pay := v_pay - 1; END LOOP;
        WHILE public.fn_to_base(v_pay, v_rate, v_pdec, v_bdec) < v_target LOOP v_pay := v_pay + 1; END LOOP;
        IF v_ccur = p_id_currency THEN v_pay := v_pay + v_change; END IF;   -- handed over = payment + change + tip
        v_pay := LEAST(v_pay, p_amount);
        v_tip := p_amount - v_pay;
      END IF;
    END IF;
  END IF;
  IF v_change > 0 AND v_ccur = p_id_currency THEN
    -- the same currency: one payment row of what stays (CHANGE GIVEN BACK RULE)
    v_pay := v_pay - v_change;
    v_change := 0;
    IF v_pay <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF v_pay > 0 THEN
    IF r.is_discharged THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    -- for this one row the rounding cap aims at what is left plus the change in another currency (fill_base, 0229)
    PERFORM pg_catalog.set_config('app.payment_change_base', v_cbase::text, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'payment', p_payment_method, v_pay, 0, p_id_staff, p_note)
    RETURNING id INTO v_pay_id;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
  END IF;
  IF v_change > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_ccur, 1, 'refund', 'cash', true, v_pay_id, -v_change, 0, p_id_staff, 'change')
    RETURNING id INTO v_change_id;
  END IF;
  IF v_tip > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'tip', p_payment_method, v_tip, 0, p_id_staff, p_note)
    RETURNING id INTO v_tip_id;
  END IF;
  RETURN pg_catalog.jsonb_build_object('payment', v_pay_id, 'change', v_change_id, 'tip', v_tip_id);
END
$$;
ALTER FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text, bigint) FROM PUBLIC;

-- rpc/record_payment.sql
CREATE FUNCTION public.record_payment(p_request_key uuid, p_id_reservation bigint, p_amount bigint, p_id_currency bigint,
  p_payment_method public.payment_method, p_change_amount bigint DEFAULT 0, p_change_id_currency bigint DEFAULT NULL,
  p_tip_amount bigint DEFAULT 0, p_keep_change boolean DEFAULT false, p_note text DEFAULT NULL, p_pay_for bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_res jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'pf', p_pay_for));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  v_res := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency, p_payment_method,
    p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note, p_pay_for);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('payment', v_res, 'amount', p_amount, 'id_currency', p_id_currency), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_res);
END
$$;
ALTER FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text, bigint) TO authenticated;
