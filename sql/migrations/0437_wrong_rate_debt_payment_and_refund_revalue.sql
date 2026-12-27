-- 0437_wrong_rate_debt_payment_and_refund_revalue.sql
-- RUNS ON: both
--
-- WHAT:    1. Makes correct_transaction(..., p_revalue => true) handle debt_payment rows saved at a mistyped rate
--             without failing on DEBT_OVERPAY or inflating business_customer.debt above what was owed:
--             - When today's rate makes the debt payment worth more than the bill's open debt plus its change (beyond
--               the 1-cent rounding cap), the debt_payment copy covers what is owed (plus change) and the excess is
--               recorded as a positive 'overpayment' and refunded immediately in p_refund_id_currency (by p_settle_way,
--               defaulting to the payment method), leaving business_customer.debt = 0 and net overpayment = 0.
--             - When today's rate makes cash change exceed the debt payment, the cash-change loss is written off as
--               'debt_write_off' so business_customer.debt never rises above what was owed before the payment (or the
--               whole shortfall is written off when p_settle_way = 'write_off').
--          2. Allows a foreign-currency refund copy revalued at today's rate in fn_reservation_transaction_refund_cap
--             when its currency and exact native amount match its reversed original, only the rate changed, and net
--             money on the bill was >= 0 before all active same-amount refund rate jumps on that bill.
-- WHY:     Before 0437, recounting a mistyped-rate debt_payment failed with DEBT_OVERPAY whenever today's rate was
--          higher (or change rate dropped), or pushed business_customer.debt above the bill's original debt when cash
--          change exceeded the revalued payment; recounting a mistyped-rate foreign refund failed at commit with
--          REFUND_MORE_THAN_PAID when the real refund exceeded what came in on the bill.
-- SAFE:    Replaces two existing functions with unchanged signatures; no table columns or saved rows change.
-- MATCHES: sql/rpc/correct_transaction.sql, sql/triggers/fn_reservation_transaction_refund_cap.sql

-- rpc/correct_transaction.sql
CREATE OR REPLACE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount numeric, p_settle_way text, p_note text,
  p_debts jsonb DEFAULT NULL, p_revalue boolean DEFAULT false, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; o public.reservation_transaction%ROWTYPE; r public.reservation%ROWTYPE;
  v_method public.payment_method; v_cust bigint; v_cur bigint; v_amt numeric; v_new bigint; v_gap numeric; v_base bigint;
  v_settled jsonb := '{}'::jsonb; v_moves boolean; p_id_reservation bigint;
  v_changes public.reservation_transaction[]; c public.reservation_transaction; v_cbase numeric;
  v_con text; v_before jsonb; sm record; v_settle text := p_settle_way; v_rate_moves boolean := false;
  v_dp_revalue boolean := false; v_owed0 numeric := 0; v_owed_cap numeric := 0; v_owed_after numeric := 0;
  v_old_net numeric := 0; v_new_net numeric := 0; v_rate_now numeric; v_new_base numeric; v_target numeric;
  v_pay_amt numeric; v_over_native numeric := 0; v_over_base numeric := 0; v_rcur bigint; v_rbase boolean;
  v_rrate numeric; v_ramt numeric; v_dwo numeric := 0;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('corrections');
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
      't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way, 'ds', p_debts, 'tr', p_revalue, 'rc', p_refund_id_currency));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
    -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
    PERFORM public.fn_check_amount(p_amount, NULL, NULL);
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'reservation_transaction', p_id_transaction); END IF;
    p_id_reservation := o.id_reservation;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
    END IF;
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
    IF o.is_change OR o.type IN ('write_off', 'debt_write_off', 'overpayment') OR o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'change rows, write-offs, overpayments and cancellations have nothing to correct', 'reservation_transaction', o.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
      PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
    END IF;
    v_moves := o.type IN ('payment', 'refund', 'debt_payment', 'tip');
    v_method := CASE WHEN v_moves THEN COALESCE(p_payment_method, o.payment_method) END;
    v_cust := CASE WHEN o.type IN ('debt', 'debt_payment') THEN COALESCE(p_id_business_customer, o.id_business_customer) ELSE o.id_business_customer END;
    v_cur := CASE WHEN v_moves THEN COALESCE(p_id_currency, o.id_currency) ELSE o.id_currency END;
    v_amt := CASE WHEN v_moves AND p_amount IS NOT NULL THEN CASE WHEN o.type = 'refund' THEN -pg_catalog.abs(p_amount) ELSE pg_catalog.abs(p_amount) END ELSE o.amount END;
    -- WRONG RATE CORRECTION RULE (0274): today's rate counts as a change only where it differs from the row's own rate, or
    -- from the rate of a change row given back with it
    IF COALESCE(p_revalue, false) AND v_moves THEN
      v_rate_moves := o.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, o.id_currency)
        OR EXISTS (SELECT 1 FROM public.reservation_transaction c0 WHERE c0.id_business = l.o_id_business AND c0.id_payment_transaction = o.id
                     AND c0.is_change AND c0.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, c0.id_currency));
    END IF;
    IF (p_payment_method IS NOT NULL AND NOT v_moves) OR ((p_id_currency IS NOT NULL OR p_amount IS NOT NULL) AND NOT v_moves)
       OR (COALESCE(p_revalue, false) AND NOT v_moves)
       OR (p_amount IS NOT NULL AND p_amount = 0)
       OR (v_method IS NOT DISTINCT FROM o.payment_method AND v_cust IS NOT DISTINCT FROM o.id_business_customer
           AND v_cur = o.id_currency AND v_amt = o.amount AND NOT v_rate_moves) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'nothing to correct, or this change is not allowed for this kind of row', 'reservation_transaction', o.id);
    END IF;
    IF v_cust IS DISTINCT FROM o.id_business_customer THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust AND is_active AND NOT is_deleted FOR UPDATE;
      IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', v_cust); END IF;
    END IF;
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;
    -- a currency the owner turned off has its own answer (0260, CLEAR ERRORS): the row's own currency may be off since. Example:
    -- a $50 card payment, dollars turned off, then fixed to cash: "currency not found" sent the manager looking for dollars
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('CURRENCY_INACTIVE', 'this currency is turned off: turn it on again in Settings to correct this row', 'currency', v_cur);
    END IF;

    -- CORRECTION CHECKED AT THE END RULE (0270): the drawer and the tips are checked once, on the final result, never between
    -- taking the old row out and putting the new one in. Example: a 10,000 cash debt payment moved from Ahmed to Omar after
    -- the drawer was emptied: taking Ahmed's out made the drawer −10,000 for a moment, and the right fix was refused.
    SELECT COALESCE(pg_catalog.jsonb_object_agg(id_currency::text, pg_catalog.jsonb_build_array(balance, tips)), '{}'::jsonb)
      INTO v_before FROM public.business_summary WHERE id_business = l.o_id_business;
    PERFORM pg_catalog.set_config('app.money_check_at_end', 'on', true);
    PERFORM pg_catalog.set_config('app.correction_todays_rate', CASE WHEN COALESCE(p_revalue, false) THEN 'on' ELSE '' END, true);

    -- cancel the row and its change rows, then save the corrected copy and the change again with it. The change is
    -- cancelled before the copy is saved (0258): a debt payment's change adds back to what is owed, so the copy is
    -- checked against the debt as it stands with neither (DEBT_OVERPAY otherwise refused a correct copy).
    SELECT COALESCE(pg_catalog.array_agg(c0 ORDER BY c0.id), '{}') INTO v_changes FROM public.reservation_transaction c0
     WHERE c0.id_business = l.o_id_business AND c0.id_payment_transaction = o.id AND c0.is_change AND c0.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = c0.id_business AND x.id_reversed_transaction = c0.id);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
    FOREACH c IN ARRAY v_changes LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_reversed_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, -c.amount, 0, c.id, p_note);
    END LOOP;
    -- the copy's rounding cap counts only the change rows that go back again with it (another currency, CHANGE GIVEN BACK
    -- RULE, 0415): a debt payment's since 0258, a bill payment's since 0275 (CORRECTION CHANGE CAP RULE). Each change at
    -- the rate its copy will take: its own, or today's when the correction counts again at today's rate (0274). Example:
    -- $20 (26,200) for a 15,000 bill with 11,195 back, saved as $200 and fixed to $20: the copy counted 26,200 and the bill
    -- 15,005; now 26,195. (0277) not revalued, each change copy keeps its own base (fill_base: same currency and amount),
    -- so its own base counts, also when it was counted exactly (CHANGE CURRENCY RULE)
    SELECT COALESCE(SUM(CASE WHEN COALESCE(p_revalue, false)
                             THEN public.fn_to_base(-x.amount, public.fn_current_rate(l.o_id_business, x.id_currency))
                             ELSE -x.amount_in_base_currency END), 0)
      INTO v_cbase FROM pg_catalog.unnest(v_changes) x WHERE x.id_currency <> v_cur;
    v_pay_amt := v_amt;
    v_dp_revalue := COALESCE(p_revalue, false) AND o.type = 'debt_payment'
      AND v_cust = o.id_business_customer AND v_cur = o.id_currency AND v_amt = o.amount;
    IF v_dp_revalue THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust FOR UPDATE;
      v_owed0 := public.fn_bill_open_debt(l.o_id_business, o.id_reservation, v_cust);
      v_old_net := o.amount_in_base_currency + COALESCE((SELECT SUM(x.amount_in_base_currency) FROM pg_catalog.unnest(v_changes) x), 0);
      v_owed_cap := GREATEST(v_owed0, v_owed0 - v_old_net);
      v_rate_now := public.fn_current_rate(l.o_id_business, v_cur);
      v_new_base := public.fn_to_base(v_amt, v_rate_now);
      v_target := GREATEST(v_owed0, 0) + v_cbase;
      -- WRONG RATE CORRECTION RULE (0437): recounting a debt payment at today's rate may make it worth more than
      -- what is owed (plus its change) beyond the 1-cent rounding cap; split off the excess into 'overpayment' and
      -- refund it immediately below so DEBT_OVERPAY does not block fixing the mistyped rate.
      IF v_owed0 > 0 AND v_new_base > v_target
         AND NOT (v_rate_now <> 1 AND v_target > 0 AND v_amt >= 0.01
                  AND public.fn_to_base(v_amt - 0.01, v_rate_now) < v_target) THEN
        IF v_rate_now = 1 THEN
          v_pay_amt := v_target;
        ELSE
          v_pay_amt := GREATEST(pg_catalog.ceil(pg_catalog.round(v_target / v_rate_now, 8) * 100) / 100, 0.01);
          WHILE public.fn_to_base(v_pay_amt, v_rate_now) < v_target LOOP v_pay_amt := v_pay_amt + 0.01; END LOOP;
          WHILE v_pay_amt > 0.01 AND public.fn_to_base(v_pay_amt, v_rate_now) > v_target
                AND public.fn_to_base(v_pay_amt - 0.01, v_rate_now) >= v_target LOOP
            v_pay_amt := v_pay_amt - 0.01;
          END LOOP;
        END IF;
        v_over_native := v_amt - v_pay_amt;
        IF v_over_native <= 0 THEN
          v_pay_amt := v_amt;
          v_over_native := 0;
        END IF;
      END IF;
    END IF;
    PERFORM pg_catalog.set_config('app.payment_change_base', CASE WHEN o.type IN ('payment', 'debt_payment') THEN v_cbase::text ELSE '' END, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_pay_amt, 0, v_cust, o.id_staff, o.id, p_note)
    RETURNING id INTO v_new;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
    -- the change again with the copy: a bill payment's as a 'refund', a debt payment's as a 'debt_payment' of the copy's customer.
    -- CHANGE GIVEN BACK RULE (0415): any change row in the copy's new currency stays cancelled (never re-inserted as same-currency change).
    FOREACH c IN ARRAY v_changes LOOP
      CONTINUE WHEN c.id_currency = v_cur;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
        id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, 'cash', true, v_new, c.amount, 0,
        CASE WHEN c.type = 'debt_payment' THEN v_cust END, c.id_staff, c.id, p_note);
    END LOOP;

    PERFORM pg_catalog.set_config('app.correction_todays_rate', '', true);

    IF v_dp_revalue THEN
      IF v_over_native > 0 THEN
        IF v_settle IS NULL THEN v_settle := v_method::text; END IF;
        IF v_settle NOT IN ('cash', 'card', 'transfer') THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'choose how the extra goes back: cash, card or transfer', 'reservation', o.id_reservation);
        END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
          amount, amount_in_base_currency, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_cur, 1, 'overpayment', v_method, v_over_native, 0, o.id_staff, p_note)
        RETURNING amount_in_base_currency INTO v_over_base;

        SELECT id, is_base INTO v_rcur, v_rbase FROM public.currency
         WHERE id_business = l.o_id_business AND is_active
           AND (id = p_refund_id_currency OR (p_refund_id_currency IS NULL AND is_base));
        IF NOT FOUND THEN
          PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_refund_id_currency), 'currency', p_refund_id_currency);
        END IF;
        IF v_rcur = v_cur THEN
          v_ramt := v_over_native;
        ELSIF v_rbase THEN
          v_ramt := v_over_base;
        ELSE
          v_rrate := public.fn_current_rate(l.o_id_business, v_rcur);
          IF v_rrate = 1 THEN
            v_ramt := v_over_base;
          ELSE
            v_ramt := GREATEST(pg_catalog.ceil(pg_catalog.round(v_over_base / v_rrate, 8) * 100) / 100, 0.01);
            WHILE public.fn_to_base(v_ramt, v_rrate) < v_over_base LOOP v_ramt := v_ramt + 0.01; END LOOP;
            WHILE v_ramt > 0.01 AND public.fn_to_base(v_ramt, v_rrate) > v_over_base
                  AND public.fn_to_base(v_ramt - 0.01, v_rrate) >= v_over_base LOOP
              v_ramt := v_ramt - 0.01;
            END LOOP;
          END IF;
        END IF;
        PERFORM pg_catalog.set_config('app.refund_base', v_over_base::text, true);
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
          amount, amount_in_base_currency, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_rcur, 1, 'overpayment', v_settle::public.payment_method, -v_ramt, 0, l.o_id_staff, p_note);
        PERFORM pg_catalog.set_config('app.refund_base', '', true);
        v_settled := pg_catalog.jsonb_build_object('refund', v_over_base,
          'refund_money', pg_catalog.jsonb_build_object('amount', v_ramt, 'id_currency', v_rcur));
      ELSE
        -- cash change at a lower real rate must not push business_customer.debt above what was owed before this payment;
        -- write off the cash-change loss (or the entire shortfall when p_settle_way = 'write_off') as 'debt_write_off'
        SELECT amount_in_base_currency - v_cbase INTO v_new_net
          FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = v_new;
        v_owed_after := public.fn_bill_open_debt(l.o_id_business, o.id_reservation, v_cust);
        IF v_settle IS NOT NULL AND v_settle NOT IN ('write_off', 'debt') AND (v_old_net > v_new_net OR v_owed_after > v_owed_cap) THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'the debt payment is now short: settle it as write_off or debt', 'reservation', o.id_reservation);
        END IF;
        IF v_settle = 'write_off' THEN
          v_dwo := LEAST(GREATEST(v_owed_after, 0), GREATEST(v_old_net - v_new_net, 0));
        ELSIF v_owed_after > v_owed_cap THEN
          v_dwo := v_owed_after - v_owed_cap;
        END IF;
        IF v_dwo > 0 THEN
          SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
          INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
            amount_in_base_currency, id_business_customer, id_staff, note)
          VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'debt_write_off', v_dwo, 0, v_cust, l.o_id_staff, p_note);
          v_settled := pg_catalog.jsonb_build_object('debt_write_off', v_dwo);
        END IF;
      END IF;
    END IF;

    SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation;
    IF r.is_discharged THEN
      v_gap := r.final_total - r.paid;
      -- WRONG RATE CORRECTION RULE (0274): only the database knows which way today's rate moved the row, so with no way
      -- given, short is written off and extra goes back the way the row was paid
      IF COALESCE(p_revalue, false) AND v_settle IS NULL THEN
        v_settle := CASE WHEN v_gap > 0 THEN 'write_off' WHEN v_gap < 0 THEN v_method::text END;
      END IF;
      SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
      IF v_gap > 0 AND v_settle = 'write_off' THEN
        -- ONE WRITE-OFF PERMISSION (0261): 'corrections', which this whole function already needs, covers the write-off too
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'write_off', v_gap, 0, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('write_off', v_gap);
      ELSIF v_gap > 0 AND v_settle = 'debt' THEN
        PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer AND is_active AND NOT is_deleted FOR UPDATE;
        IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', p_id_business_customer); END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
          id_business_customer, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'debt', v_gap, 0, p_id_business_customer, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('debt', v_gap);
      ELSIF v_gap < 0 THEN
        IF v_settle IS NULL OR v_settle NOT IN ('cash', 'card', 'transfer') THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'choose how the extra goes back: cash, card or transfer', 'reservation', o.id_reservation);
        END IF;
        v_settled := public.fn_money_back(l.o_id_business, l.o_id_staff, o.id_reservation, -v_gap, v_settle::public.payment_method, p_note, p_debts, p_refund_id_currency);
      ELSIF v_gap > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'the bill is now short: settle it as write_off or debt', 'reservation', o.id_reservation);
      END IF;
    END IF;
    -- the same two rules as trg_business_summary_no_negative_balance and _no_negative_tips, on the final result: a drawer
    -- or tips may not end lower than they were and below 0 (0422)
    PERFORM pg_catalog.set_config('app.money_check_at_end', '', true);
    FOR sm IN SELECT id_currency, balance, tips FROM public.business_summary WHERE id_business = l.o_id_business LOOP
      IF sm.balance < 0 AND sm.balance < COALESCE((v_before -> sm.id_currency::text ->> 0)::numeric, 0) THEN
        PERFORM public.fn_raise('INSUFFICIENT_FUNDS',
          pg_catalog.format('insufficient funds in currency %s (business %s): the drawer would be %s', sm.id_currency, l.o_id_business, sm.balance),
          'business_summary', sm.id_currency);
      END IF;
      IF sm.tips < 0 AND sm.tips < COALESCE((v_before -> sm.id_currency::text ->> 1)::numeric, 0) THEN
        PERFORM public.fn_raise('TIPS_EXCEEDED',
          pg_catalog.format('tips handed out in currency %s (business %s) would be more than collected', sm.id_currency, l.o_id_business),
          'business_summary', sm.id_currency);
      END IF;
    END LOOP;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'update', pg_catalog.jsonb_build_object(
      'corrected_by', v_new, 'payment_method', v_method, 'id_business_customer', v_cust, 'id_currency', v_cur, 'amount', v_amt,
      'settled', v_settled, 'todays_rate', COALESCE(p_revalue, false), 'note', p_note), l.o_id_staff, NULL);
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
      pg_catalog.jsonb_build_object('cancelled', o.id, 'corrected', v_new, 'settled', v_settled));
EXCEPTION WHEN check_violation THEN
  -- DEBT RULE: the customer's debt table rules refuse it; give the cashier the reason and the next step (CLEAR ERRORS, 0130)
  GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
  IF v_con = 'business_customer_debt_check' THEN
    PERFORM public.fn_raise('DEBT_ALREADY_PAID', 'part of this debt was already paid: cancel that payment first', 'reservation_transaction', p_id_transaction);
  ELSIF v_con = 'business_customer_removed_no_debt_check' THEN
    PERFORM public.fn_raise('CUSTOMER_REMOVED', 'this customer was removed: their debt can no longer change', 'reservation_transaction', p_id_transaction);
  END IF;
  RAISE;
END;
END
$$;
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) TO authenticated;

-- triggers/fn_reservation_transaction_refund_cap.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_refund_cap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_in numeric; v_in_no_change numeric; v_jump numeric;
BEGIN
  IF NEW.type = 'overpayment' THEN
    SELECT COALESCE(SUM(amount_in_base_currency), 0) INTO v_in
      FROM public.reservation_transaction
     WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
       AND type = 'overpayment';
    IF v_in < 0 THEN
      PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: overpayment returned would leave %s (below 0)',
        NEW.id_reservation, v_in), 'reservation', NEW.id_reservation);
    END IF;
    RETURN NULL;
  END IF;
  SELECT COALESCE(SUM(amount_in_base_currency), 0),
         COALESCE(SUM(amount_in_base_currency) FILTER (WHERE NOT is_change), 0)
    INTO v_in, v_in_no_change
    FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
     AND type IN ('payment', 'refund', 'debt_payment');
  IF v_in < 0 THEN
    -- WRONG RATE CORRECTION RULE (0274): a payment saved at a mistyped rate whose change was already handed out may end
    -- below 0 when revalued at today's rate (correct_transaction writes off the gap). Checked from the rows themselves so
    -- no caller can bypass the cap by setting app.correction_todays_rate: non-change money in is still >= 0, and this row
    -- is either the revalued change copy or the reversal of the same-currency payment that was revalued with change.
    -- Example: $2 cash at 13,100 gave 11,200 IQD back; at 1,310 only 2,620 came in, and 8,580 of cash given out is written off.
    IF v_in_no_change >= 0 AND (
      (NEW.is_change AND NEW.id_corrected_transaction IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.reservation_transaction n
          JOIN public.reservation_transaction o ON o.id_business = n.id_business AND o.id = n.id_corrected_transaction
          JOIN public.reservation_transaction co ON co.id_business = NEW.id_business AND co.id = NEW.id_corrected_transaction
         WHERE n.id_business = NEW.id_business AND n.id = NEW.id_payment_transaction
           AND n.id_currency = o.id_currency
           AND (n.exchange_rate <> o.exchange_rate OR NEW.exchange_rate <> co.exchange_rate)))
      OR (NEW.id_reversed_transaction IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.reservation_transaction n
         WHERE n.id_business = NEW.id_business AND n.id_corrected_transaction = NEW.id_reversed_transaction
           AND n.id_currency = NEW.id_currency
           AND EXISTS (SELECT 1 FROM public.reservation_transaction c
                         JOIN public.reservation_transaction co ON co.id_business = c.id_business AND co.id = c.id_corrected_transaction
                        WHERE c.id_business = n.id_business AND c.id_payment_transaction = n.id
                          AND c.is_change AND c.id_corrected_transaction IS NOT NULL
                          AND (n.exchange_rate <> NEW.exchange_rate OR c.exchange_rate <> co.exchange_rate))))
    ) THEN
      RETURN NULL;
    END IF;
    -- WRONG RATE CORRECTION RULE (0437): a foreign-currency refund saved at a mistyped rate whose real value at today's
    -- rate exceeds what came in on the bill (correct_transaction writes off the gap). Checked from the rows themselves:
    -- same currency and exact same native amount as the reversed original, only the rate changed, and net money was >= 0
    -- before all active same-amount refund rate jumps on this bill. Example: $38.17 refunded at 131 (counted 5,000) on a
    -- 15,000 bill; at 1,310 it is 50,002.7.
    IF NEW.type = 'refund' AND NOT NEW.is_change AND NEW.id_corrected_transaction IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.reservation_transaction o
       WHERE o.id_business = NEW.id_business AND o.id = NEW.id_corrected_transaction
         AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount
         AND NEW.exchange_rate <> o.exchange_rate
         AND EXISTS (SELECT 1 FROM public.reservation_transaction rev
                      WHERE rev.id_business = o.id_business AND rev.id_reversed_transaction = o.id)
    ) THEN
      WITH RECURSIVE chain AS (
        SELECT x.id, x.id_corrected_transaction, x.id_currency, x.amount, x.amount_in_base_currency
          FROM public.reservation_transaction x
         WHERE x.id_business = NEW.id_business AND x.id_reservation = NEW.id_reservation
           AND x.type = 'refund' AND NOT x.is_change AND x.id_corrected_transaction IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction r2
                            WHERE r2.id_business = x.id_business AND r2.id_reversed_transaction = x.id)
        UNION ALL
        SELECT ox.id, ox.id_corrected_transaction, ox.id_currency, ox.amount, ox.amount_in_base_currency
          FROM chain c
          JOIN public.reservation_transaction ox ON ox.id_business = NEW.id_business AND ox.id = c.id_corrected_transaction
         WHERE ox.type = 'refund' AND NOT ox.is_change
           AND ox.id_currency = c.id_currency AND ox.amount = c.amount
           AND EXISTS (SELECT 1 FROM public.reservation_transaction r1
                        WHERE r1.id_business = ox.id_business AND r1.id_reversed_transaction = ox.id)
      )
      SELECT COALESCE(SUM(c.amount_in_base_currency - ox.amount_in_base_currency), 0) INTO v_jump
        FROM chain c
        JOIN public.reservation_transaction ox ON ox.id_business = NEW.id_business AND ox.id = c.id_corrected_transaction
       WHERE ox.type = 'refund' AND NOT ox.is_change
         AND ox.id_currency = c.id_currency AND ox.amount = c.amount
         AND EXISTS (SELECT 1 FROM public.reservation_transaction r1
                      WHERE r1.id_business = ox.id_business AND r1.id_reversed_transaction = ox.id);
      IF v_in - v_jump >= 0 THEN
        RETURN NULL;
      END IF;
    END IF;
    PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: net money on this bill would be %s (below 0)',
      NEW.id_reservation, v_in), 'reservation', NEW.id_reservation);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_refund_cap() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_refund_cap() FROM PUBLIC;
