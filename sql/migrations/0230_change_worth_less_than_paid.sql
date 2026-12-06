-- 0230_change_worth_less_than_paid
--
-- RUNS ON: both
-- WHAT:    Change given back in another currency must be worth less than the money handed over, both turned into the
--          base currency at the owner's rates; otherwise the payment is refused (INVALID_VALUE) and nothing is saved.
--          1. fn_take_payment checks it first (the same message as change too big in the same currency).
--          2. The table holds it too: trg_reservation_transaction_change_cash refuses a change row worth as much as its
--             payment or more (DATABASE IS THE GATE RULE). A change row copied by correct_transaction is valued as saved.
-- WHY:     In the same currency change could never be bigger than what was handed over; between two currencies nothing
--          limited it. Example: a 165,000 bill "paid" by a card never swiped, then "$1 cash, 100,000 IQD change": the bill
--          closed, the drawer count still matched, and the cashier kept 100,000 IQD.
-- SAFE:    No table changes and no row is touched; the trigger checks only new rows and skips sync pushes (as before), so a
--          shop on the version before never stops its sync. No function input changes.
-- MATCHES: sql/rpc/fn_take_payment.sql, sql/triggers/fn_reservation_transaction_change_cash.sql;
--          sql/RULES.md CHANGE GIVEN BACK RULE

-- rpc/fn_take_payment.sql
CREATE OR REPLACE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount bigint,
  p_id_currency bigint, p_payment_method public.payment_method, p_change_amount bigint, p_change_id_currency bigint,
  p_tip_amount bigint, p_keep_change boolean, p_note text)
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
ALTER FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text) FROM PUBLIC;

-- triggers/fn_reservation_transaction_change_cash.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_change_cash()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.reservation_transaction%ROWTYPE; v_bdec integer; v_cbase bigint;
BEGIN
  SELECT * INTO p FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_payment_transaction;
  IF NOT FOUND OR p.type <> 'payment' OR p.payment_method <> 'cash' THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', pg_catalog.format('change %s is given back only for a cash payment', NEW.id_payment_transaction),
      'reservation_transaction', NEW.id_payment_transaction);
  END IF;
  -- this fires before trg_reservation_transaction_fill_base, so the change's base value is worked out here: a change row
  -- copied by correct_transaction keeps the value saved on the row it copies (as fill_base does), a new one takes the
  -- owner's rate now; the payment is valued at the rate saved on it
  SELECT decimal_places INTO v_bdec FROM public.currency WHERE id_business = NEW.id_business AND is_base;
  SELECT pg_catalog.abs(amount_in_base_currency) INTO v_cbase FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction AND id_currency = NEW.id_currency AND amount = NEW.amount;
  IF v_cbase IS NULL THEN
    v_cbase := public.fn_to_base(pg_catalog.abs(NEW.amount), public.fn_current_rate(NEW.id_business, NEW.id_currency),
      (SELECT decimal_places FROM public.currency WHERE id_business = NEW.id_business AND id = NEW.id_currency), v_bdec);
  END IF;
  IF v_cbase >= public.fn_to_base(p.amount, p.exchange_rate,
       (SELECT decimal_places FROM public.currency WHERE id_business = NEW.id_business AND id = p.id_currency), v_bdec) THEN
    PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('change for payment %s must be worth less than the money handed over', p.id),
      'reservation_transaction', p.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_change_cash() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_change_cash() FROM PUBLIC;
