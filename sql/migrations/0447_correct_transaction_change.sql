-- 0447_correct_transaction_change.sql
--
-- RUNS ON:  both
-- WHAT:     Extends correct_transaction with optional trailing inputs p_change_amount (DEFAULT NULL) and
--           p_change_id_currency (DEFAULT NULL) so cash change linked to a payment or debt_payment can be edited,
--           added, replaced in another currency, or cleared (p_change_amount = 0, also letting a cash payment with
--           change be corrected to card or transfer) in the same atomic correction. Aligns
--           fn_reservation_transaction_change_cash (same-currency edited change uses the original change row's rate,
--           CORRECTION RATE RULE) and fn_reservation_transaction_fill_base (allows app.change_base 1-cent snapping on
--           edited change copies, CHANGE CURRENCY RULE).
-- WHY:      When a cashier mistyped a cross-currency cash payment on a closed bill or debt payment (for example $50 USD
--           with 50,500 IQD change instead of $20 USD with 11,200 IQD change on a 15,000 IQD bill), correct_transaction
--           blindly re-inserted the old 50,500 IQD change row alongside the $20 payment, which trg_reservation_transaction_change_cash
--           refused with INVALID_VALUE (change >= payment). Even fixing $50 → $40 left 50,500 IQD change attached, creating
--           a false write-off and wrong IQD drawer balance; and fixing cash-with-change to card/transfer was refused with
--           CHANGE_NEEDS_CASH.
-- SAFE:     Keeps all 11 existing inputs in place and defaults p_change_amount = NULL, p_change_id_currency = NULL (old
--           11-arg callers keep exact legacy behavior and identical request_key fingerprints: Going back). Drops the old
--           11-arg signature before creating the 13-arg one so 11-arg calls are never ambiguous. Never combines explicit
--           change editing with p_revalue = true so the worth check on new/edited change can never be bypassed.
-- MATCHES:  sql/rpc/correct_transaction.sql, sql/triggers/fn_reservation_transaction_change_cash.sql,
--           sql/triggers/fn_reservation_transaction_fill_base.sql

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
  IF NEW.id_corrected_transaction IS NOT NULL AND COALESCE(pg_catalog.current_setting('app.correction_todays_rate', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  -- this fires before trg_reservation_transaction_fill_base, so the change's base value is worked out here: a change row
  -- copied unchanged keeps the saved base, a same-currency amount edit keeps the original change row's rate (CORRECTION
  -- RATE RULE, 0271, 0447), and a new or other-currency change takes today's rate; the payment is valued at its own rate
  SELECT CASE WHEN amount = NEW.amount THEN pg_catalog.abs(amount_in_base_currency)
              ELSE public.fn_to_base(pg_catalog.abs(NEW.amount), exchange_rate) END
    INTO v_cbase FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction AND id_currency = NEW.id_currency;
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

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_raw_left numeric; v_left numeric; v_raw_owed numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE; v_rate numeric; v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'reservation_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  -- WRONG RATE CORRECTION RULE (0274): correct_transaction asked for today's rate (app.correction_todays_rate), for a row saved
  -- while the owner's rate was mistyped: the copy and its change take today's rate like a new row
  IF NEW.id_corrected_transaction IS NOT NULL AND COALESCE(pg_catalog.current_setting('app.correction_todays_rate', true), '') <> 'on' THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction;
    IF FOUND AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount THEN
      NEW.exchange_rate := o.exchange_rate;
      NEW.amount_in_base_currency := o.amount_in_base_currency;
      RETURN NEW;
    END IF;
    IF FOUND AND o.id_currency = NEW.id_currency THEN v_rate := o.exchange_rate; END IF;
  END IF;
  -- CORRECTION RATE RULE (0271): a corrected amount in the same currency keeps the row's own rate, the one the money was
  -- handed over at; only a change of currency takes today's.
  NEW.exchange_rate := COALESCE(v_rate, public.fn_current_rate(NEW.id_business, NEW.id_currency));
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'reservation_transaction', NULL);
  END IF;
  IF NEW.type = 'payment' THEN
    SELECT final_total - paid INTO v_raw_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    v_left := v_raw_left + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.exchange_rate <> 1 AND v_raw_left > 0 AND v_left > 0 AND NEW.amount >= 0.01
       AND v_base > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      v_base := v_left;
    END IF;
  ELSIF NEW.type IN ('refund', 'debt_payment') AND NEW.is_change
        AND COALESCE(pg_catalog.current_setting('app.change_base', true), '') <> '' THEN
    -- CHANGE CURRENCY RULE (0277, debt payments 0278, corrections 0447): all the extra back in another currency counts
    -- exactly what the bill or the debt got above what was left (app.change_base, set by fn_take_payment,
    -- record_debt_payment or correct_transaction for this one row) when within one cent of it. Unchanged change copies
    -- already returned above with their original base.
    v_left := NULLIF(pg_catalog.current_setting('app.change_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      v_base := -v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    v_raw_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer);
    v_owed := v_raw_owed + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.exchange_rate <> 1 AND v_raw_owed > 0 AND v_owed > 0 AND NEW.amount >= 0.01
       AND v_base > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      v_base := v_owed;
    END IF;
  ELSIF ((NEW.type = 'refund' AND NOT NEW.is_change) OR (NEW.type = 'overpayment' AND NEW.amount < 0))
        AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.refund_base', true), '') <> '' THEN
    v_left := NULLIF(pg_catalog.current_setting('app.refund_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      v_base := -v_left;
    END IF;
  END IF;
  PERFORM public.fn_check_amount(v_base, 'reservation_transaction', NULL);   -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  NEW.amount_in_base_currency := v_base;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;

-- rpc/correct_transaction.sql
DROP FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint);

CREATE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount numeric, p_settle_way text, p_note text,
  p_debts jsonb DEFAULT NULL, p_revalue boolean DEFAULT false, p_refund_id_currency bigint DEFAULT NULL,
  p_change_amount numeric DEFAULT NULL, p_change_id_currency bigint DEFAULT NULL)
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
  v_change_set boolean := p_change_amount IS NOT NULL; v_change numeric := COALESCE(p_change_amount, 0);
  v_ccur bigint := CASE WHEN COALESCE(p_change_amount, 0) > 0 THEN p_change_id_currency ELSE NULL END;
  v_change_moves boolean := false; v_keep_change_row boolean := false; v_chg_corr_id bigint := NULL;
  v_chg_staff bigint := NULL; v_crate numeric; v_prate numeric; v_raw_target numeric; v_pbase_est numeric;
  v_got numeric; v_change_snap numeric := NULL;
  v_dp_revalue boolean := false; v_owed0 numeric := 0; v_owed_cap numeric := 0; v_owed_after numeric := 0;
  v_old_net numeric := 0; v_new_net numeric := 0; v_rate_now numeric; v_new_base numeric; v_target numeric;
  v_pay_amt numeric; v_over_native numeric := 0; v_over_base numeric := 0; v_rcur bigint; v_rbase boolean;
  v_rrate numeric; v_ramt numeric; v_dwo numeric := 0;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('corrections');
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
      't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way, 'ds', p_debts, 'tr', p_revalue, 'rc', p_refund_id_currency)
      || CASE WHEN p_change_amount IS NOT NULL OR p_change_id_currency IS NOT NULL
              THEN pg_catalog.jsonb_build_object('ch', p_change_amount, 'cc', p_change_id_currency)
              ELSE '{}'::jsonb END);
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
    -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
    PERFORM public.fn_check_amount(p_amount, NULL, NULL);
    PERFORM public.fn_check_amount(p_change_amount, NULL, NULL);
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
    SELECT COALESCE(pg_catalog.array_agg(c0 ORDER BY c0.id), '{}') INTO v_changes FROM public.reservation_transaction c0
     WHERE c0.id_business = l.o_id_business AND c0.id_payment_transaction = o.id AND c0.is_change AND c0.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = c0.id_business AND x.id_reversed_transaction = c0.id);
    v_moves := o.type IN ('payment', 'refund', 'debt_payment', 'tip');
    v_method := CASE WHEN v_moves THEN COALESCE(p_payment_method, o.payment_method) END;
    v_cust := CASE WHEN o.type IN ('debt', 'debt_payment') THEN COALESCE(p_id_business_customer, o.id_business_customer) ELSE o.id_business_customer END;
    v_cur := CASE WHEN v_moves THEN COALESCE(p_id_currency, o.id_currency) ELSE o.id_currency END;
    v_amt := CASE WHEN v_moves AND p_amount IS NOT NULL THEN CASE WHEN o.type = 'refund' THEN -pg_catalog.abs(p_amount) ELSE pg_catalog.abs(p_amount) END ELSE o.amount END;
    -- explicit change edit (0447): only on payment / debt_payment, never combined with p_revalue
    IF p_change_amount IS NULL AND p_change_id_currency IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'give a change amount with the change currency', 'reservation_transaction', o.id);
    END IF;
    IF v_change_set THEN
      IF o.type NOT IN ('payment', 'debt_payment') OR COALESCE(p_revalue, false) THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'change can only be edited on a payment or debt payment, and not with today''s rate', 'reservation_transaction', o.id);
      END IF;
      IF v_change < 0 THEN
        PERFORM public.fn_raise('NEGATIVE_VALUE', 'the change must be 0 or more', 'reservation_transaction', o.id);
      END IF;
      IF v_change > 0 THEN
        IF v_method <> 'cash' THEN
          PERFORM public.fn_raise('CHANGE_NEEDS_CASH', 'change is given back only for a cash payment', 'reservation_transaction', o.id);
        END IF;
        IF v_ccur IS NULL THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'choose the currency of the change', 'reservation_transaction', o.id);
        END IF;
        PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_ccur;
        IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_ccur); END IF;
        PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_ccur AND is_active;
        IF NOT FOUND THEN
          PERFORM public.fn_raise('CURRENCY_INACTIVE', 'this currency is turned off: turn it on again in Settings to correct this row', 'currency', v_ccur);
        END IF;
        IF v_ccur = v_cur THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'change must be in another currency; enter the net payment amount instead', 'reservation_transaction', o.id);
        END IF;
        v_change_moves := NOT (pg_catalog.cardinality(v_changes) = 1 AND v_changes[1].id_currency = v_ccur AND -v_changes[1].amount = v_change);
      ELSE
        v_change_moves := pg_catalog.cardinality(v_changes) > 0;
      END IF;
    END IF;
    -- WRONG RATE CORRECTION RULE (0274): today's rate counts as a change only where it differs from the row's own rate, or
    -- from the rate of a change row given back with it
    IF COALESCE(p_revalue, false) AND v_moves THEN
      v_rate_moves := o.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, o.id_currency)
        OR EXISTS (SELECT 1 FROM pg_catalog.unnest(v_changes) c0 WHERE c0.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, c0.id_currency));
    END IF;
    IF (p_payment_method IS NOT NULL AND NOT v_moves) OR ((p_id_currency IS NOT NULL OR p_amount IS NOT NULL) AND NOT v_moves)
       OR (COALESCE(p_revalue, false) AND NOT v_moves)
       OR (p_amount IS NOT NULL AND p_amount = 0)
       OR (v_method IS NOT DISTINCT FROM o.payment_method AND v_cust IS NOT DISTINCT FROM o.id_business_customer
           AND v_cur = o.id_currency AND v_amt = o.amount AND NOT v_rate_moves AND NOT v_change_moves) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'nothing to correct, or this change is not allowed for this kind of row', 'reservation_transaction', o.id);
    END IF;
    IF v_cust IS DISTINCT FROM o.id_business_customer THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust AND is_active AND NOT is_deleted FOR UPDATE;
      IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', v_cust); END IF;
    END IF;
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('CURRENCY_INACTIVE', 'this currency is turned off: turn it on again in Settings to correct this row', 'currency', v_cur);
    END IF;

    -- CORRECTION CHECKED AT THE END RULE (0270): the drawer and the tips are checked once, on the final result
    SELECT COALESCE(pg_catalog.jsonb_object_agg(id_currency::text, pg_catalog.jsonb_build_array(balance, tips)), '{}'::jsonb)
      INTO v_before FROM public.business_summary WHERE id_business = l.o_id_business;
    PERFORM pg_catalog.set_config('app.money_check_at_end', 'on', true);
    PERFORM pg_catalog.set_config('app.correction_todays_rate', CASE WHEN COALESCE(p_revalue, false) THEN 'on' ELSE '' END, true);

    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
    FOREACH c IN ARRAY v_changes LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_reversed_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, -c.amount, 0, c.id, p_note);
    END LOOP;
    IF v_change_set THEN
      IF v_change > 0 THEN
        v_keep_change_row := pg_catalog.cardinality(v_changes) = 1 AND v_changes[1].id_currency = v_ccur;
        v_prate := CASE WHEN v_cur = o.id_currency THEN o.exchange_rate ELSE public.fn_current_rate(l.o_id_business, v_cur) END;
        IF v_keep_change_row THEN
          v_chg_corr_id := v_changes[1].id;
          v_chg_staff := v_changes[1].id_staff;
          v_crate := v_changes[1].exchange_rate;
          v_cbase := CASE WHEN -v_changes[1].amount = v_change THEN -v_changes[1].amount_in_base_currency
                          ELSE public.fn_to_base(v_change, v_crate) END;
        ELSE
          v_crate := public.fn_current_rate(l.o_id_business, v_ccur);
          v_cbase := public.fn_to_base(v_change, v_crate);
        END IF;
        IF v_cbase = 0 THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'reservation_transaction', o.id);
        END IF;
        IF v_cbase >= public.fn_to_base(v_amt, v_prate) THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation_transaction', o.id);
        END IF;
        IF NOT (v_keep_change_row AND -v_changes[1].amount = v_change) AND v_crate <> 1 AND v_change >= 0.01 THEN
          IF o.type = 'payment' THEN
            SELECT final_total - paid INTO v_raw_target FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation;
          ELSE
            PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust FOR UPDATE;
            v_raw_target := public.fn_bill_open_debt(l.o_id_business, o.id_reservation, v_cust);
          END IF;
          v_pbase_est := CASE WHEN v_cur = o.id_currency AND v_amt = o.amount THEN o.amount_in_base_currency
                              ELSE public.fn_to_base(v_amt, v_prate) END;
          v_got := v_pbase_est - v_raw_target;
          IF v_raw_target > 0 AND v_got > 0
             AND public.fn_to_base(v_change - 0.01, v_crate) < v_got
             AND public.fn_to_base(v_change + 0.01, v_crate) > v_got THEN
            v_cbase := v_got;
            v_change_snap := v_got;
          END IF;
        END IF;
      ELSE
        v_cbase := 0;
      END IF;
    ELSE
      SELECT COALESCE(SUM(CASE WHEN COALESCE(p_revalue, false)
                               THEN public.fn_to_base(-x.amount, public.fn_current_rate(l.o_id_business, x.id_currency))
                               ELSE -x.amount_in_base_currency END), 0)
        INTO v_cbase FROM pg_catalog.unnest(v_changes) x WHERE x.id_currency <> v_cur;
    END IF;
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
    IF v_change_set THEN
      IF v_change > 0 THEN
        PERFORM pg_catalog.set_config('app.change_base', COALESCE(v_change_snap::text, ''), true);
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
          id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
        VALUES (l.o_id_business, o.id_reservation, v_ccur, 1,
          CASE WHEN o.type = 'debt_payment' THEN 'debt_payment'::public.reservation_transaction_type ELSE 'refund'::public.reservation_transaction_type END,
          'cash', true, v_new, -v_change, 0,
          CASE WHEN o.type = 'debt_payment' THEN v_cust END, COALESCE(v_chg_staff, o.id_staff), v_chg_corr_id, p_note);
        PERFORM pg_catalog.set_config('app.change_base', '', true);
      END IF;
    ELSE
      FOREACH c IN ARRAY v_changes LOOP
        CONTINUE WHEN c.id_currency = v_cur;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
          id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
        VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, 'cash', true, v_new, c.amount, 0,
          CASE WHEN c.type = 'debt_payment' THEN v_cust END, c.id_staff, c.id, p_note);
      END LOOP;
    END IF;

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
      IF COALESCE(p_revalue, false) AND v_settle IS NULL THEN
        v_settle := CASE WHEN v_gap > 0 THEN 'write_off' WHEN v_gap < 0 THEN v_method::text END;
      END IF;
      SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
      IF v_gap > 0 AND v_settle = 'write_off' THEN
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
      'settled', v_settled, 'todays_rate', COALESCE(p_revalue, false), 'note', p_note)
      || CASE WHEN v_change_set
              THEN pg_catalog.jsonb_build_object('change', v_change, 'change_currency', v_ccur)
              ELSE '{}'::jsonb END,
      l.o_id_staff, NULL);
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
      pg_catalog.jsonb_build_object('cancelled', o.id, 'corrected', v_new, 'settled', v_settled));
EXCEPTION WHEN check_violation THEN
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
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint, numeric, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint, numeric, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint, numeric, bigint) TO authenticated;
