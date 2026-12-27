-- 0420_cent_step_rounded_down
--
-- RUNS ON: both
-- WHAT:    fn_refund_money and fn_take_payment ("keep the change") step down by 0.01 when fn_to_base(amount, rate)
--          strictly exceeds the base target and fn_to_base(amount - 0.01, rate) already rounds to >= target.
-- WHY:     0418 chose ceil(round(target / rate, 8) * 100) / 100 (unrounded coverage), while the rounding-cap trigger
--          (trg_reservation_transaction_fill_base) only caps amount_in_base_currency when fn_to_base(amount - 0.01, rate)
--          < target (3-decimal rounded). Whenever (amount - 0.01) * rate fell in [target - 0.0005, target), e.g. $1.19 USD
--          at 1 USD = 1.37 CAD (1.63 CAD rounds to $1.190 while 1.64 CAD rounds to $1.197), picking 1.64 CAD skipped the
--          cap, blocking refunds with BILL_CLOSED and overpaying bills on keep-the-change with PAID_TOO_MUCH. Stepping down
--          only when fn_to_base(amount, rate) > target keeps weak currencies (rate <= 0.05, e.g. USD -> IQD/IRR) unchanged.
-- SAFE:    Replaces fn_refund_money and fn_take_payment with unchanged signatures; no table columns or saved rows change.
-- MATCHES: sql/rpc/fn_refund_money.sql; sql/rpc/fn_take_payment.sql; sql/RULES.md CENT STEP RULE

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
  -- currencies never underpay; step down by 0.01 when fn_to_base overshoots p_base and one cent less already rounds to p_base)
  IF v_base THEN
    v_amount := p_base;
  ELSE
    v_rate := public.fn_current_rate(p_id_business, v_cur);
    v_amount := GREATEST(pg_catalog.ceil(pg_catalog.round(p_base / v_rate, 8) * 100) / 100, 0.01);
    WHILE public.fn_to_base(v_amount, v_rate) < p_base LOOP v_amount := v_amount + 0.01; END LOOP;
    WHILE v_amount > 0.01 AND public.fn_to_base(v_amount, v_rate) > p_base
          AND public.fn_to_base(v_amount - 0.01, v_rate) >= p_base LOOP
      v_amount := v_amount - 0.01;
    END LOOP;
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

-- rpc/fn_take_payment.sql
CREATE OR REPLACE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_change_amount numeric, p_change_id_currency bigint,
  p_tip_amount numeric, p_keep_change boolean, p_note text, p_pay_for numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  r public.reservation%ROWTYPE; v_pay numeric := p_amount; v_tip numeric := COALESCE(p_tip_amount, 0);
  v_change numeric := COALESCE(p_change_amount, 0); v_ccur bigint := COALESCE(p_change_id_currency, p_id_currency);
  v_left numeric; v_target numeric; v_cbase numeric := 0; v_rate numeric;
  v_pay_id bigint; v_change_id bigint; v_tip_id bigint; v_got numeric;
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
  -- what this money pays for (0232; with all the change back too, 0281): above 0, and not more than is left now. More than
  -- is left means the cashier saw an older bill (another tablet paid meanwhile): refused, so the extra is never counted
  -- against the wrong amount. Example: 21,500 typed for Sara's share, but Omar paid 15,000 on the other tablet.
  IF p_pay_for IS NOT NULL THEN
    IF p_pay_for <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'what this money pays for must be more than 0', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(p_pay_for, 'reservation', p_id_reservation);
    IF p_pay_for > r.final_total - r.paid THEN
      PERFORM public.fn_raise('BILL_CHANGED', pg_catalog.format('only %s is left to pay now, not %s: look at the bill again',
        r.final_total - r.paid, p_pay_for), 'reservation', p_id_reservation);
    END IF;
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
  -- change in another currency, in the base: the payment covers what is left plus it (the rounding cap aims there too)
  IF v_change > 0 AND v_ccur <> p_id_currency THEN
    v_cbase := public.fn_to_base(v_change, public.fn_current_rate(p_id_business, v_ccur));
    -- change worth as much as the money handed over or more, both at the owner's rates, is refused (0230): the table's
    -- trg_reservation_transaction_change_cash holds it too. Why: "$1 cash, 100,000 IQD change" took cash from the drawer.
    IF v_cbase >= public.fn_to_base(p_amount, public.fn_current_rate(p_id_business, p_id_currency)) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF COALESCE(p_keep_change, false) THEN
    -- the part of the bill this money pays for (0232): the rest goes on a debt, a write-off or another payer
    v_left := COALESCE(p_pay_for, r.final_total - r.paid);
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
      IF public.fn_to_base(p_amount - CASE WHEN v_ccur = p_id_currency THEN v_change ELSE 0 END, v_rate) > v_target THEN
        -- in the base currency (v_rate = 1), v_target is already exact (0417: 3-decimal totals split with zero drift);
        -- in another currency, find the smallest amount in steps of 0.01 (CENT STEP RULE, 0244, 0418, 0420) whose rounded
        -- value covers v_target (rounded to 8 decimals first to absorb 15-decimal rate rounding without shifting weak
        -- currencies, then stepped down by 0.01 if fn_to_base overshoots v_target and one cent less already rounds to it)
        IF v_rate = 1 THEN
          v_pay := v_target;
        ELSE
          v_pay := GREATEST(pg_catalog.ceil(pg_catalog.round(v_target / v_rate, 8) * 100) / 100, 0.01);
          WHILE public.fn_to_base(v_pay, v_rate) < v_target LOOP v_pay := v_pay + 0.01; END LOOP;
          WHILE v_pay > 0.01 AND public.fn_to_base(v_pay, v_rate) > v_target
                AND public.fn_to_base(v_pay - 0.01, v_rate) >= v_target LOOP
            v_pay := v_pay - 0.01;
          END LOOP;
        END IF;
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
    -- for this one row the rounding cap aims at what is left plus the change in another currency (fill_base, 0229), and with
    -- what this money pays for at that part only (0264: the cap moves down by what stays for the debt, write-off or other
    -- payer). Why: aimed at all that was left, a dollar share was saved above its part and the bill could not close. Example:
    -- 15,000 left, $10 keep the change for a 10,000 share: saved 10,008.4, and the 5,000 debt then found only 4,991.6 left.
    PERFORM pg_catalog.set_config('app.payment_change_base',
      (COALESCE(p_pay_for - (r.final_total - r.paid), 0) + v_cbase)::text, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'payment', p_payment_method, v_pay, 0, p_id_staff, p_note)
    RETURNING id INTO v_pay_id;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
  END IF;
  IF v_change > 0 THEN
    -- CHANGE CURRENCY RULE (0277): the extra all back in another currency rounds to its cent, so it counts exactly what the
    -- bill got above what was left when within one cent of it (fill_base reads app.change_base for this one row). Why:
    -- counted at its rounded value, 20,000 IQD on 15,000 with $3.82 back left the bill paid 14,995.8, and it could not close.
    -- Against what this money pays for when it settles one share (0281). Why: measured against the whole bill, Sara's share
    -- paid with $3.82 back counted 5,004.2, and Ahmed's 15,000 on the tab no longer fitted what was left (BILL_UNPAID).
    IF NOT COALESCE(p_keep_change, false) AND v_pay_id IS NOT NULL THEN
      SELECT amount_in_base_currency - COALESCE(p_pay_for, r.final_total - r.paid) INTO v_got
        FROM public.reservation_transaction WHERE id_business = p_id_business AND id = v_pay_id;
      PERFORM pg_catalog.set_config('app.change_base', CASE WHEN v_got > 0 THEN v_got::text ELSE '' END, true);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_ccur, 1, 'refund', 'cash', true, v_pay_id, -v_change, 0, p_id_staff, 'change')
    RETURNING id INTO v_change_id;
    PERFORM pg_catalog.set_config('app.change_base', '', true);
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
ALTER FUNCTION public.fn_take_payment(bigint, bigint, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_take_payment(bigint, bigint, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) FROM PUBLIC;
