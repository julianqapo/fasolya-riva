-- fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
--   p_id_currency bigint, p_payment_method public.payment_method, p_change_amount numeric, p_change_id_currency bigint,
--   p_tip_amount numeric, p_keep_change boolean, p_note text, p_pay_for numeric DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The one payment logic, shared by record_payment and close_bill: the payment row, change given
--            back (CHANGE GIVEN BACK RULE: same currency → one net row; another currency → payment, then a
--            linked cash change row), and a tip or "keep the change" (TIP RULE: the payment covers exactly
--            what is left, the rest is the tip; nothing left → it is all tip). Keep the change goes with change given
--            back (0229): "give 200 back, keep the rest" — the payment covers what is left plus the change, the rest
--            is the tip. Change in another currency moves the payment's rounding cap by its base value
--            (app.payment_change_base, read by trg_reservation_transaction_fill_base for this one row).
--            All the extra back in another currency (no keep the change): the change counts exactly what the bill got above
--            what was left when it is within one cent of it (app.change_base, read by fill_base for the change row: CHANGE
--            CURRENCY RULE, 0277). Example: 20,000 IQD on 15,000, $3.82 back at 1,310 counts 5,000, and the bill is paid 15,000.
--            What this money pays for (p_pay_for, 0232): the part of the bill this money settles, in the base currency, when
--            the rest of the bill goes on a debt, a write-off or another payer; the payment covers it (plus any change) and
--            the rest is the tip, and the rounding cap aims at that part (0264). Empty = all that is left. Example: 31,500
--            left, 10,000 goes on Omar's debt, Sara hands 25,000 for the other 21,500 and says keep the change: payment
--            21,500, tip 3,500. With all the extra back (0281) the change counts against that part too, so a share paid with
--            change in another currency leaves exactly the debt or write-off typed. Example: 30,000 left, 15,000 on Ahmed's
--            tab, Sara hands 20,000 IQD and gets $3.82 back: it counts 5,000, and 15,000 is left for Ahmed.
-- INPUTS:    the business and staff (from the caller's login); the bill; the money handed over (amount, currency,
--            method); change given back (amount, currency); a tip amount, or keep the change; a note; what this money pays
--            for (base currency, empty = all that is left)
-- OUTPUT:    {"payment": id or null, "change": id or null, "tip": id or null}
-- TABLES:    reservation (lock), currency (read: active), reservation_transaction (insert)
-- LOCKS:     the bill FOR UPDATE; the money rows' triggers lock the rate, the customer and the drawer rows
-- CHECKS:    bill in this business (NOT_FOUND); amount > 0, change and tip >= 0 (NEGATIVE_VALUE); a method, and
--            never keep the change with a tip typed apart (INVALID_VALUE); no change with keep the change when nothing
--            is left to pay (INVALID_VALUE); an active currency of this business, the change's too
--            (NOT_FOUND); a payment only on an open bill (BILL_CLOSED; a tip may come after closing);
--            change only for a cash payment (CHANGE_NEEDS_CASH, CHANGE GIVEN BACK RULE, 0096; the table's
--            trg_reservation_transaction_change_cash holds it too); change smaller than the amount, in the same
--            currency or worth less at the owner's rates in another one (INVALID_VALUE, 0230; the table holds it too);
--            what it pays for above 0 (NEGATIVE_VALUE) and at most what is left now (BILL_CHANGED: another tablet paid
--            meanwhile, 0232)
-- CALLED BY: record_payment, close_bill
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, CHANGE_NEEDS_CASH, BILL_CLOSED, BILL_CHANGED, RATE_MISSING, INSUFFICIENT_FUNDS,
--            NUMBER_TOO_BIG (an amount, change or tip above 10^15, NUMBER LIMIT RULE, 0144), AMOUNT_DECIMALS (fn_check_amount)

CREATE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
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
    -- 0436: never set app.payment_change_base when nothing is left to pay (v_left <= 0), so a foreign payment with change on
    -- an already-paid or overpaid open bill never snaps down and erases overpayment credit.
    v_left := COALESCE(p_pay_for, r.final_total - r.paid);
    PERFORM pg_catalog.set_config('app.payment_change_base',
      CASE WHEN v_left > 0 THEN (COALESCE(p_pay_for - (r.final_total - r.paid), 0) + v_cbase)::text ELSE '' END, true);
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
    -- 0436: only when something was left to pay (v_left > 0), so an already-paid or overpaid open bill never snaps change
    -- above the payment and wipes out overpayment credit.
    IF NOT COALESCE(p_keep_change, false) AND v_pay_id IS NOT NULL THEN
      v_left := COALESCE(p_pay_for, r.final_total - r.paid);
      IF v_left > 0 THEN
        SELECT amount_in_base_currency - v_left INTO v_got
          FROM public.reservation_transaction WHERE id_business = p_id_business AND id = v_pay_id;
        PERFORM pg_catalog.set_config('app.change_base', CASE WHEN v_got > 0 THEN v_got::text ELSE '' END, true);
      END IF;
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
