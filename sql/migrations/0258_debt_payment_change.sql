-- 0258_debt_payment_change
--
-- RUNS ON: both
-- WHAT:    A debt payment can give change back, as a bill payment can (CHANGE GIVEN BACK RULE). record_debt_payment takes
--          the change (p_change_amount, p_change_id_currency, last, with defaults): cash only (CHANGE_NEEDS_CASH), worth
--          less than the money handed over (INVALID_VALUE). In the payment's own currency it saves one debt payment row of
--          what stays; in another currency the debt payment row, then a change row: a negative cash 'debt_payment' row,
--          is_change, linked to it, of the same customer and bill. The table's rules allow that change row
--          (amount_sign_check, change_cash_check, trg_reservation_transaction_change_cash). The overpay check, the rounding
--          cap and the customer's debt count only what stays for that row (app.payment_change_base), so the debt never
--          dips below 0 between the two rows. correct_transaction cancels the change before it saves the corrected copy,
--          and saves the change again with the copy's customer.
-- WHY:     A customer who pays a debt with a foreign note gets local change back, but the app refused it (DEBT_OVERPAY), so
--          the cashier typed the debt amount in dinars: the dollar drawer looked 20 short and the dinar drawer 15,000 over
--          at night. Example: Ahmed owes 15,000 IQD and hands Lana $20 (26,200 at 1,310); she gives 11,200 IQD back. Now
--          the app records $20 in, 11,200 IQD out, and his 15,000 paid.
-- SAFE:    The old inputs keep their names and places and the new ones have defaults, so an app on the version before still
--          pays (Going back); a payment with no change saves exactly what it did. The two table rules only allow more: every
--          saved row already passes them, so they are added NOT VALID and validated at once. A shop on the version before
--          never makes a debt change row, so its sync is never refused.
-- MATCHES: sql/rpc/record_debt_payment.sql, sql/rpc/correct_transaction.sql, sql/tables/reservation_transaction.sql,
--          sql/triggers/fn_reservation_transaction_change_cash.sql, sql/triggers/fn_reservation_transaction_fill_base.sql,
--          sql/triggers/fn_reservation_transaction_overpay_debt.sql, sql/triggers/fn_business_customer_debt.sql;
--          sql/RULES.md CHANGE GIVEN BACK RULE

ALTER TABLE public.reservation_transaction DROP CONSTRAINT reservation_transaction_amount_sign_check;
ALTER TABLE public.reservation_transaction ADD CONSTRAINT reservation_transaction_amount_sign_check CHECK (
    id_reversed_transaction IS NOT NULL
    OR (type = 'refund' AND amount < 0)
    OR (type = 'debt_payment' AND is_change AND amount < 0)
    OR (type IN ('debt', 'write_off', 'debt_write_off') AND amount <> 0)
    OR (type NOT IN ('refund', 'debt', 'write_off', 'debt_write_off') AND NOT is_change AND amount > 0)) NOT VALID;
ALTER TABLE public.reservation_transaction VALIDATE CONSTRAINT reservation_transaction_amount_sign_check;
ALTER TABLE public.reservation_transaction DROP CONSTRAINT reservation_transaction_change_cash_check;
ALTER TABLE public.reservation_transaction ADD CONSTRAINT reservation_transaction_change_cash_check CHECK (
    NOT is_change OR (type IN ('refund', 'debt_payment') AND payment_method = 'cash')) NOT VALID;
ALTER TABLE public.reservation_transaction VALIDATE CONSTRAINT reservation_transaction_change_cash_check;

DROP FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text);

-- rpc/record_debt_payment.sql
CREATE FUNCTION public.record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL, p_change_amount numeric DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_change_id bigint; v_pay numeric := p_amount;
  v_change numeric := COALESCE(p_change_amount, 0); v_ccur bigint := COALESCE(p_change_id_currency, p_id_currency); v_cbase numeric := 0;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  -- the change joins the request's fingerprint only when there is one, so a tap from before 0258 keeps its fingerprint
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_debt_payment', pg_catalog.jsonb_build_object(
    'bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method)
    || CASE WHEN v_change <> 0 THEN pg_catalog.jsonb_build_object('ch', v_change, 'cc', v_ccur) ELSE '{}'::jsonb END);
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  PERFORM public.fn_check_amount(v_change, 'reservation', NULL);
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR v_change < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0, the change 0 or more', 'business_customer', p_id_business_customer);
  END IF;
  IF p_payment_method IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method', 'business_customer', p_id_business_customer);
  END IF;
  -- CHANGE GIVEN BACK RULE (0096): change is cash out of the drawer, given only for cash handed over
  IF v_change > 0 AND p_payment_method <> 'cash' THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', 'change is given back only for a cash payment; charge the card the exact amount',
      'business_customer', p_id_business_customer);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  IF v_change > 0 THEN
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_ccur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', v_ccur), 'currency', v_ccur);
    END IF;
  END IF;
  IF v_change > 0 AND v_ccur <> p_id_currency THEN
    -- another currency: both at the owner's rates, the change worth less than the money handed over (0230), as on a bill
    v_cbase := public.fn_to_base(v_change, public.fn_current_rate(l.o_id_business, v_ccur));
    IF v_cbase >= public.fn_to_base(p_amount, public.fn_current_rate(l.o_id_business, p_id_currency)) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'business_customer', p_id_business_customer);
    END IF;
  ELSIF v_change > 0 THEN
    -- the same currency: one debt payment row of what stays (CHANGE GIVEN BACK RULE)
    v_pay := p_amount - v_change; v_change := 0;
    IF v_pay <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'business_customer', p_id_business_customer);
    END IF;
  END IF;
  -- for this one row the overpay check, the rounding cap and the customer's debt count only what stays: the money handed
  -- over minus the change that follows it (app.payment_change_base, read by fill_base, overpay_debt and the debt trigger)
  PERFORM pg_catalog.set_config('app.payment_change_base', v_cbase::text, true);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, p_id_currency, 1, 'debt_payment', p_payment_method, v_pay, 0, p_id_business_customer,
    l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
  IF v_change > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_ccur, 1, 'debt_payment', 'cash', true, v_id, -v_change, 0, p_id_business_customer,
      l.o_id_staff, 'change')
    RETURNING id INTO v_change_id;
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_payment', 'amount', v_pay, 'id_currency', p_id_currency, 'id_business_customer', p_id_business_customer,
    'change', v_change, 'change_currency', CASE WHEN v_change > 0 THEN v_ccur END), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id, 'change', v_change_id));
END
$$;
ALTER FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text, numeric, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text, numeric, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text, numeric, bigint) TO authenticated;


-- rpc/correct_transaction.sql
CREATE OR REPLACE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount numeric, p_settle_way text, p_note text,
  p_debts jsonb DEFAULT NULL)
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
  v_con text;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('corrections');
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
      't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way, 'ds', p_debts));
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
    -- a debt payment's copy counts only what stays once its change goes back again (app.payment_change_base, 0258)
    SELECT COALESCE(SUM(-x.amount_in_base_currency), 0) INTO v_cbase FROM pg_catalog.unnest(v_changes) x;
    PERFORM pg_catalog.set_config('app.payment_change_base', CASE WHEN o.type = 'debt_payment' THEN v_cbase::text ELSE '' END, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_amt, 0, v_cust, o.id_staff, o.id, p_note)
    RETURNING id INTO v_new;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
    -- the change again with the copy: a bill payment's as a 'refund', a debt payment's as a 'debt_payment' of the copy's customer
    FOREACH c IN ARRAY v_changes LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
        id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, 'cash', true, v_new, c.amount, 0,
        CASE WHEN c.type = 'debt_payment' THEN v_cust END, c.id_staff, c.id, p_note);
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
        v_settled := public.fn_money_back(l.o_id_business, l.o_id_staff, o.id_reservation, -v_gap, p_settle_way::public.payment_method, p_note, p_debts);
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

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_left numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'reservation_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  IF NEW.id_corrected_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction;
    IF FOUND AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount THEN
      NEW.exchange_rate := o.exchange_rate;
      NEW.amount_in_base_currency := o.amount_in_base_currency;
      RETURN NEW;
    END IF;
  END IF;
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.type = 'payment' THEN
    -- the cap aims at what is left plus the change given back with this payment in another currency, which fn_take_payment
    -- sets for this one row (app.payment_change_base, 0229). Why: aimed at what is left alone, a whole-dollar payment was cut
    -- to the bill and the change then left it short. Example: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500.
    SELECT final_total - paid + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0) INTO v_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    IF NEW.amount_in_base_currency > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      NEW.amount_in_base_currency := v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    -- the cap aims at what is owed plus the change given back with this debt payment in another currency (0258)
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer)
      + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.amount_in_base_currency > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      NEW.amount_in_base_currency := v_owed;
    END IF;
  END IF;
  RETURN NEW;
END
$$;

-- triggers/fn_reservation_transaction_overpay_debt.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_overpay_debt()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE; v_type public.reservation_transaction_type; v_res bigint; v_cust bigint;
        v_amt numeric; v_owed numeric;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_res := o.id_reservation; v_cust := o.id_business_customer; v_amt := -o.amount_in_base_currency;
  ELSE
    v_type := NEW.type; v_res := NEW.id_reservation; v_cust := NEW.id_business_customer; v_amt := NEW.amount_in_base_currency;
  END IF;
  -- PAID DEBT STAYS (0140): a debt that goes down must still cover what this customer paid or was forgiven on this bill.
  -- Example: Omar's dinner was put on Ahmed's tab by mistake and Ahmed paid 1,000 of it; moving it to Omar first would
  -- leave Ahmed's 1,000 on a bill he no longer owes. Staff cancel that payment first, then move the debt.
  IF v_type = 'debt' AND v_amt < 0 THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
    v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
    IF v_owed + v_amt < 0 THEN
      PERFORM public.fn_raise('DEBT_ALREADY_PAID',
        pg_catalog.format('bill %s: customer %s already paid part of this debt (still owed on it: %s); cancel that payment first',
          v_res, v_cust, v_owed), 'business_customer', v_cust);
    END IF;
    RETURN NEW;
  END IF;
  IF v_type NOT IN ('debt_payment', 'debt_write_off') OR v_amt <= 0 THEN
    RETURN NEW;
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
  PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
  v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
  -- a new debt payment with change given back in another currency (0258): only what stays pays the debt, so the money
  -- handed over may be worth the debt plus the change that follows it (app.payment_change_base, set by record_debt_payment
  -- for this one row). Example: $20 (26,200) for a 15,000 debt with 11,200 IQD back.
  IF NEW.id_reversed_transaction IS NULL AND v_type = 'debt_payment' THEN
    v_owed := v_owed + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
  END IF;
  IF v_amt > v_owed THEN
    PERFORM public.fn_raise('DEBT_OVERPAY', pg_catalog.format('debt overpay: bill %s owes %s, attempted %s', v_res, v_owed, v_amt),
      'business_customer', v_cust);
  END IF;
  RETURN NEW;
END
$$;

-- triggers/fn_business_customer_debt.sql
CREATE OR REPLACE FUNCTION public.fn_business_customer_debt()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.business_customer
     SET debt = debt + CASE
       WHEN NEW.type = 'debt' THEN NEW.amount_in_base_currency
       -- change given back with a debt payment (0258) was already counted with its payment, which takes off only what
       -- stays: the debt never dips below 0 between the two rows (CHECK debt >= 0 is checked at once). A cancellation of
       -- either counts by its own sign, after its payment's.
       WHEN NEW.is_change AND NEW.id_reversed_transaction IS NULL THEN 0
       WHEN NEW.type = 'debt_payment' AND NEW.id_reversed_transaction IS NULL
         THEN -(NEW.amount_in_base_currency - COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0))
       ELSE -NEW.amount_in_base_currency END
   WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  RETURN NULL;
END
$$;
