-- 0130_debt_refusal_codes
--
-- RUNS ON: both
-- WHAT:    cancel_transaction and correct_transaction name the two debt refusals: DEBT_ALREADY_PAID when cancelling or
--          moving a debt would put the customer below 0 because part of it was already paid, and CUSTOMER_REMOVED when it
--          would change a removed customer's debt. The table rules (business_customer_debt_check,
--          business_customer_removed_no_debt_check) already refused both; the function now gives each its own code.
-- WHY:     CLEAR ERRORS: both came back as a bare check error with no code, so the bill screen showed "Something went
--          wrong". Example: Ahmed's 1,500 tab was Omar's meal; Ahmed already paid 1,000; the cashier taps Cancel and
--          learns nothing. Now: "cancel that payment first".
-- SAFE:    Replaces two functions with the same inputs; no table changes.
-- MATCHES: sql/rpc/cancel_transaction.sql, sql/rpc/correct_transaction.sql

-- sql/rpc/cancel_transaction.sql
CREATE OR REPLACE FUNCTION public.cancel_transaction(p_id_transaction bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.reservation_transaction%ROWTYPE; v_ids jsonb := '[]'::jsonb; v_id bigint; ch record;
  v_con text;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('cancel_payment');
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('payment %s not found', p_id_transaction), 'reservation_transaction', p_id_transaction);
    END IF;
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
    IF o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'reservation_transaction', o.id);
    END IF;
    IF o.is_change THEN
      PERFORM public.fn_raise('CHANGE_LINKED', 'change is cancelled only with its payment', 'reservation_transaction', o.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
      PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note)
    RETURNING id INTO v_id;
    v_ids := v_ids || pg_catalog.to_jsonb(v_id);
    FOR ch IN SELECT c.* FROM public.reservation_transaction c
               WHERE c.id_business = l.o_id_business AND c.id_payment_transaction = o.id AND c.is_change
                 AND c.id_reversed_transaction IS NULL
                 AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                                  WHERE x.id_business = c.id_business AND x.id_reversed_transaction = c.id)
    LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
        amount_in_base_currency, id_reversed_transaction, note)
      VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, ch.type, -ch.amount, 0, ch.id, p_note)
      RETURNING id INTO v_id;
      v_ids := v_ids || pg_catalog.to_jsonb(v_id);
    END LOOP;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'insert',
      pg_catalog.jsonb_build_object('cancelled', v_ids, 'note', p_note), l.o_id_staff, NULL);
    RETURN pg_catalog.jsonb_build_object('cancelled', v_ids);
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

-- sql/rpc/correct_transaction.sql
CREATE OR REPLACE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount bigint, p_settle_way text, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; o public.reservation_transaction%ROWTYPE; r public.reservation%ROWTYPE; ch record;
  v_method public.payment_method; v_cust bigint; v_cur bigint; v_amt bigint; v_new bigint; v_gap bigint; v_base bigint;
  v_settled jsonb := '{}'::jsonb; v_moves boolean; p_id_reservation bigint;
  v_con text;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('corrections');
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
      't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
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
    IF (p_payment_method IS NOT NULL AND NOT v_moves) OR ((p_id_currency IS NOT NULL OR p_amount IS NOT NULL) AND NOT v_moves)
       OR (p_amount IS NOT NULL AND p_amount = 0)
       OR (v_method IS NOT DISTINCT FROM o.payment_method AND v_cust IS NOT DISTINCT FROM o.id_business_customer
           AND v_cur = o.id_currency AND v_amt = o.amount) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'nothing to correct, or this change is not allowed for this kind of row', 'reservation_transaction', o.id);
    END IF;
    IF v_cust IS DISTINCT FROM o.id_business_customer THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust AND is_active AND NOT is_deleted FOR UPDATE;
      IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', v_cust); END IF;
    END IF;
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;

    -- cancel the row and its change rows, then save the corrected copy and the change again with it
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_amt, 0, v_cust, o.id_staff, o.id, p_note)
    RETURNING id INTO v_new;
    FOR ch IN SELECT c.* FROM public.reservation_transaction c WHERE c.id_business = l.o_id_business AND c.id_payment_transaction = o.id
                 AND c.is_change AND c.id_reversed_transaction IS NULL
                 AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = c.id_business AND x.id_reversed_transaction = c.id) LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_reversed_transaction, note)
      VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, ch.type, -ch.amount, 0, ch.id, p_note);
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
        id_payment_transaction, amount, amount_in_base_currency, id_staff, id_corrected_transaction, note)
      VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, 'refund', 'cash', true, v_new, ch.amount, 0, ch.id_staff, ch.id, p_note);
    END LOOP;

    SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation;
    IF r.is_discharged THEN
      v_gap := r.final_total - r.paid;
      SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
      IF v_gap > 0 AND p_settle_way = 'write_off' THEN
        IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
          PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
        END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'write_off', v_gap, 0, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('write_off', v_gap);
      ELSIF v_gap > 0 AND p_settle_way = 'debt' THEN
        PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer AND is_active AND NOT is_deleted FOR UPDATE;
        IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', p_id_business_customer); END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
          id_business_customer, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'debt', v_gap, 0, p_id_business_customer, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('debt', v_gap);
      ELSIF v_gap < 0 THEN
        IF p_settle_way NOT IN ('cash', 'card', 'transfer') THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'choose how the extra goes back: cash, card or transfer', 'reservation', o.id_reservation);
        END IF;
        v_settled := public.fn_money_back(l.o_id_business, l.o_id_staff, o.id_reservation, -v_gap, p_settle_way::public.payment_method, p_note);
      ELSIF v_gap > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'the bill is now short: settle it as write_off or debt', 'reservation', o.id_reservation);
      END IF;
    END IF;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'update', pg_catalog.jsonb_build_object(
      'corrected_by', v_new, 'payment_method', v_method, 'id_business_customer', v_cust, 'id_currency', v_cur, 'amount', v_amt,
      'settled', v_settled, 'note', p_note), l.o_id_staff, NULL);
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
