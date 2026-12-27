-- 0415_correction_same_currency_change
--
-- RUNS ON: both
-- WHAT:    1. correct_transaction skips re-inserting any change row whose currency matches the corrected payment's new
--             currency (its reversal stays in place, nothing is deleted), and excludes it from app.payment_change_base.
--          2. trg_reservation_transaction_change_cash also refuses any new change row in the same currency as its payment
--             (INVALID_VALUE, CHANGE GIVEN BACK RULE, DATABASE IS THE GATE RULE).
-- WHY:     CHANGE GIVEN BACK RULE: a change row exists only in a currency other than its payment's. Previously, fixing a
--          foreign cash payment's currency to the change row's currency (e.g. $100 USD + 10,000 IQD change corrected to
--          100,000 IQD) re-inserted the 10,000 IQD change row attached to the new IQD payment.
-- SAFE:    Replaces two functions with unchanged signatures; no table columns or saved rows change, and sync pushes still
--          bypass the trigger.
-- MATCHES: sql/rpc/correct_transaction.sql; sql/triggers/fn_reservation_transaction_change_cash.sql;
--          sql/RULES.md CHANGE GIVEN BACK RULE

-- triggers/fn_reservation_transaction_change_cash.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_change_cash()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.reservation_transaction%ROWTYPE; v_cbase numeric;
BEGIN
  SELECT * INTO p FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_payment_transaction;
  -- a bill payment's change is a 'refund' row, a debt payment's (0258) a 'debt_payment' row of the same customer and bill
  IF NOT FOUND OR p.payment_method <> 'cash' OR NOT ((p.type = 'payment' AND NEW.type = 'refund')
     OR (p.type = 'debt_payment' AND NEW.type = 'debt_payment' AND NEW.id_business_customer = p.id_business_customer
         AND NEW.id_reservation = p.id_reservation)) THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', pg_catalog.format('change %s is given back only for a cash payment', NEW.id_payment_transaction),
      'reservation_transaction', NEW.id_payment_transaction);
  END IF;
  -- CHANGE GIVEN BACK RULE (0415): a change row exists only in another currency; same-currency change is netted into the payment
  IF NEW.id_currency = p.id_currency THEN
    PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('change for payment %s must be in another currency', p.id),
      'reservation_transaction', p.id);
  END IF;
  -- WRONG RATE CORRECTION RULE (0274): a change row copied by a correction at today's rate is cash already handed out, worked
  -- out at the mistyped rate; it may be worth more than the payment now, and correct_transaction writes off the gap. Only
  -- this check is skipped, never the cash one above, and only for a copy (id_corrected_transaction), which only
  -- correct_transaction saves; it sets app.correction_todays_rate on every call.
  -- Example: the dollar typed 13,100; $2 cash on a 15,000 bill gave 11,200 IQD back; at 1,310 the $2 is 2,620, and the
  -- check refused the correction although the 11,200 really left the drawer.
  IF NEW.id_corrected_transaction IS NOT NULL AND COALESCE(pg_catalog.current_setting('app.correction_todays_rate', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  -- this fires before trg_reservation_transaction_fill_base, so the change's base value is worked out here: a change row
  -- copied by correct_transaction keeps the value saved on the row it copies (as fill_base does), a new one takes the
  -- owner's rate now; the payment is valued at the rate saved on it
  SELECT pg_catalog.abs(amount_in_base_currency) INTO v_cbase FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction AND id_currency = NEW.id_currency AND amount = NEW.amount;
  IF v_cbase IS NULL THEN
    v_cbase := public.fn_to_base(pg_catalog.abs(NEW.amount), public.fn_current_rate(NEW.id_business, NEW.id_currency));
  END IF;
  IF v_cbase >= public.fn_to_base(p.amount, p.exchange_rate) THEN
    PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('change for payment %s must be worth less than the money handed over', p.id),
      'reservation_transaction', p.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_change_cash() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_change_cash() FROM PUBLIC;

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
    IF o.is_change OR o.type IN ('write_off', 'debt_write_off') OR o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'change rows, write-offs and cancellations have nothing to correct', 'reservation_transaction', o.id);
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
    PERFORM pg_catalog.set_config('app.payment_change_base', CASE WHEN o.type IN ('payment', 'debt_payment') THEN v_cbase::text ELSE '' END, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_amt, 0, v_cust, o.id_staff, o.id, p_note)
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
    -- may not end lower than it was and below 0; tips may not end below 0 when they were not
    PERFORM pg_catalog.set_config('app.money_check_at_end', '', true);
    FOR sm IN SELECT id_currency, balance, tips FROM public.business_summary WHERE id_business = l.o_id_business LOOP
      IF sm.balance < 0 AND sm.balance < COALESCE((v_before -> sm.id_currency::text ->> 0)::numeric, 0) THEN
        PERFORM public.fn_raise('INSUFFICIENT_FUNDS',
          pg_catalog.format('insufficient funds in currency %s (business %s): the drawer would be %s', sm.id_currency, l.o_id_business, sm.balance),
          'business_summary', sm.id_currency);
      END IF;
      IF sm.tips < 0 AND COALESCE((v_before -> sm.id_currency::text ->> 1)::numeric, 0) >= 0 THEN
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
