-- fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount bigint,
--   p_id_currency bigint, p_payment_method public.payment_method, p_change_amount bigint, p_change_id_currency bigint,
--   p_tip_amount bigint, p_keep_change boolean, p_note text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The one payment logic, shared by record_payment and close_bill: the payment row, change given
--            back (CHANGE GIVEN BACK RULE: same currency → one net row; another currency → payment, then a
--            linked cash change row), and a tip or "keep the change" (TIP RULE: the payment covers exactly
--            what is left, the rest is the tip; nothing left → it is all tip).
-- INPUTS:    the business and staff (from the caller's login); the bill; the money handed over (amount, currency,
--            method); change given back (amount, currency); a tip amount, or keep the change; a note
-- OUTPUT:    {"payment": id or null, "change": id or null, "tip": id or null}
-- TABLES:    reservation (lock), currency (read), reservation_transaction (insert)
-- LOCKS:     the bill FOR UPDATE; the money rows' triggers lock the rate, the customer and the drawer rows
-- CHECKS:    bill in this business (NOT_FOUND); amount > 0, change and tip >= 0 (NEGATIVE_VALUE); a method and
--            either change/tip or keep the change (INVALID_VALUE); an active currency of this business
--            (NOT_FOUND); a payment only on an open bill (BILL_CLOSED; a tip may come after closing);
--            change only for a cash payment (CHANGE_NEEDS_CASH, CHANGE GIVEN BACK RULE, 0096; the table's
--            trg_reservation_transaction_change_cash holds it too); change in the same currency smaller than the
--            amount (INVALID_VALUE)
-- CALLED BY: record_payment, close_bill
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, CHANGE_NEEDS_CASH, BILL_CLOSED, RATE_MISSING, INSUFFICIENT_FUNDS,
--            NUMBER_TOO_BIG (an amount, change or tip above 10^15, NUMBER LIMIT RULE, 0144)

CREATE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount bigint,
  p_id_currency bigint, p_payment_method public.payment_method, p_change_amount bigint, p_change_id_currency bigint,
  p_tip_amount bigint, p_keep_change boolean, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  r public.reservation%ROWTYPE; v_pay bigint := p_amount; v_tip bigint := COALESCE(p_tip_amount, 0);
  v_change bigint := COALESCE(p_change_amount, 0); v_left bigint; v_rate numeric; v_pdec integer; v_bdec integer;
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
  IF p_payment_method IS NULL OR (COALESCE(p_keep_change, false) AND (v_change > 0 OR v_tip > 0)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method, and either keep the change or give change / a tip', 'reservation', p_id_reservation);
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

  IF COALESCE(p_keep_change, false) THEN
    v_left := r.final_total - r.paid;
    IF v_left <= 0 THEN
      v_pay := 0; v_tip := p_amount;
    ELSE
      v_rate := public.fn_current_rate(p_id_business, p_id_currency);
      SELECT ci.decimal_places, cb.decimal_places INTO v_pdec, v_bdec
        FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
       WHERE ci.id_business = p_id_business AND ci.id = p_id_currency;
      IF public.fn_to_base(p_amount, v_rate, v_pdec, v_bdec) > v_left THEN
        -- the smallest amount in this currency that covers what is left; the rest is the tip
        v_pay := pg_catalog.ceil(v_left::numeric / (v_rate * pg_catalog.power(10::numeric, (v_bdec - v_pdec)::numeric)))::bigint;
        WHILE v_pay > 1 AND public.fn_to_base(v_pay - 1, v_rate, v_pdec, v_bdec) >= v_left LOOP v_pay := v_pay - 1; END LOOP;
        WHILE public.fn_to_base(v_pay, v_rate, v_pdec, v_bdec) < v_left LOOP v_pay := v_pay + 1; END LOOP;
        v_pay := LEAST(v_pay, p_amount);
        v_tip := p_amount - v_pay;
      END IF;
    END IF;
  ELSIF v_change > 0 AND COALESCE(p_change_id_currency, p_id_currency) = p_id_currency THEN
    v_pay := p_amount - v_change;
    v_change := 0;
    IF v_pay <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF v_pay > 0 THEN
    IF r.is_discharged THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'payment', p_payment_method, v_pay, 0, p_id_staff, p_note)
    RETURNING id INTO v_pay_id;
  END IF;
  IF v_change > 0 THEN
    PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = p_change_id_currency AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_change_id_currency), 'currency', p_change_id_currency);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_change_id_currency, 1, 'refund', 'cash', true, v_pay_id, -v_change, 0, p_id_staff, 'change')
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
