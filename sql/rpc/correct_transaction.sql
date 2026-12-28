-- correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
--   p_id_business_customer bigint, p_id_currency bigint, p_amount numeric, p_settle_way text, p_note text,
--   p_debts jsonb DEFAULT NULL, p_revalue boolean DEFAULT false, p_refund_id_currency bigint DEFAULT NULL,
--   p_change_amount numeric DEFAULT NULL, p_change_id_currency bigint DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Fixes a bill money row saved with the wrong method (payment, refund, debt payment, tip), on the wrong customer
--            (debt, debt payment), or with the wrong currency, amount or cash change (payment, refund, debt payment, tip):
--            cancels it and saves a corrected copy (id_corrected_transaction). Same currency and amount keep the original's rate.
--            A payment's change rows are cancelled and either saved again unchanged (p_change_amount NULL) or replaced/cleared
--            (p_change_amount >= 0, 0447) with the new payment, and the copy's rounding cap counts them as a new payment's does
--            (0275, CORRECTION CHANGE CAP RULE); a debt payment's change too (0258), cancelled before the copy is saved, and
--            the copy then takes off the debt only what stays. On a closed bill any gap is settled in the same call: paid short →
--            'write_off' (with 'corrections', like the rest) or 'debt' (p_id_business_customer); paid above → MONEY BACK with
--            p_settle_way as the refund method.
-- INPUTS:    p_request_key; the row; the right method / customer / currency / amount (NULL = keep); how a gap is settled; a note
-- INPUTS (0253): p_debts, whose tab the money comes off and how much: [{"id_business_customer", "amount"}] (base currency);
--            NULL = everyone on the bill's tab, the first put on it first; [] = nobody's (SEVERAL ON THE TAB RULE, fn_money_back)
-- INPUTS (0274): p_revalue, true = the row was saved while the owner's rate was mistyped: the copy (and its change) is
--            counted at today's rate, also with the same currency and amount (WRONG RATE CORRECTION RULE). On a closed bill
--            the gap it makes is settled as p_settle_way says; with none, short → 'write_off', extra → money back the way
--            the row was paid. On a debt payment (0437), if today's rate makes the payment worth more than what is owed on
--            the bill, the debt payment copy covers what is owed (plus its change) and the extra is recorded as an
--            'overpayment' and refunded immediately (by p_settle_way, or the way it was paid, in p_refund_id_currency); if
--            today's rate makes cash change exceed the payment, the cash-change loss is written off as 'debt_write_off' so
--            the customer's debt never rises above what was owed (or the whole shortfall is written off with 'write_off').
--            Example: the dollar typed 13,100 for 1,310; a $5 payment counted 65,500 and closed a
--            65,500 bill; fixed at today's 1,310 it is 6,550, and 58,950 is written off so the loss shows in the reports.
-- INPUTS (0276): p_refund_id_currency, the currency money going back is handed over in, any active one (REFUND CURRENCY
--            RULE); NULL = the base currency, sent only by an app one version back (Going back)
-- INPUTS (0447): p_change_amount, p_change_id_currency: edit or clear cash change given back with a payment or debt_payment
--            (NULL = keep existing change rows as before; 0 = drop all change rows, also allowing cash → card/transfer;
--            > 0 = replace with this change in active p_change_id_currency <> payment currency, cash only, worth less than
--            the payment, never combined with p_revalue). Same-currency edit keeps the old change row's rate (CORRECTION RATE
--            RULE); a new or edited foreign change within 1 cent of the extra above what is left/owed snaps to that exact
--            extra (CHANGE CURRENCY RULE).
-- OUTPUT:    {"cancelled": id, "corrected": id, "settled": …} (settled.refund_money: what is handed over, in its currency)
-- TABLES:    reservation, business_customer (lock), reservation_transaction (read, insert), log
-- LOCKS:     business lock and staff row, request_key; the bill FOR UPDATE, then the customers FOR UPDATE. The drawer rows
--            (business_summary) are read before and after without a lock of their own: every writer of them holds the
--            business lock (CORRECTION CHECKED AT THE END RULE, 0270)
-- CHECKS:    permission 'corrections'; a note (NOTE_REQUIRED); row in this business (NOT_FOUND), not a change row, write-off,
--            forgiven debt or cancellation, not already cancelled (INVALID_VALUE, ALREADY_CANCELLED); each change allowed
--            for its type and something changes (INVALID_VALUE; today's rate: a row of payment, refund, debt payment or
--            tip, and a rate that differs from today's, its own or its change's; explicit change: payment or debt_payment,
--            not with p_revalue, >= 0 (NEGATIVE_VALUE), cash only when > 0 (CHANGE_NEEDS_CASH), active currency different from
--            payment's (NOT_FOUND, CURRENCY_INACTIVE, INVALID_VALUE), worth less than the payment (INVALID_VALUE)); an active
--            customer for a debt (CUSTOMER_INACTIVE); the old customer's debt not below 0 because part of it was already paid
--            (DEBT_ALREADY_PAID), and no change to a removed customer's debt (CUSTOMER_REMOVED): the table rules refuse both,
--            and the function names the reason (0130); a debt moved off a bill the old customer already paid part of
--            (DEBT_ALREADY_PAID, by trigger, PAID DEBT STAYS, 0140); the drawer and the tips once, on the final result
--            (INSUFFICIENT_FUNDS, TIPS_EXCEEDED: CORRECTION CHECKED AT THE END RULE, 0270)
-- CALLED BY: bill history screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOTE_REQUIRED, NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, ALREADY_CANCELLED, CUSTOMER_INACTIVE, AMOUNT_DECIMALS, BILL_CHANGED,
--            REFUND_MORE_THAN_PAID (fn_money_back, 0253; or lowering a payment / debt_payment already refunded, by trigger, 0414)
--            DEBT_OVERPAY, DEBT_NEEDS_CONFIRMATION (moving a debt onto an app customer: DEBT CONFIRMED FIRST RULE), DEBT_NEEDS_INTERNET (the shop PC), INSUFFICIENT_FUNDS, TIPS_EXCEEDED, CHANGE_NEEDS_CASH (a payment that gave change made card or transfer without clearing change, or change > 0 on card/transfer), RATE_MISSING, DEBT_ALREADY_PAID, CUSTOMER_REMOVED,
--            CURRENCY_INACTIVE (the row's currency, or the one chosen for payment or change, is turned off: 0260, 0447), NUMBER_TOO_BIG (fn_check_amount)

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

    -- cancel the row and its change rows, then save the corrected copy and its change. The change is
    -- cancelled before the copy is saved (0258): a debt payment's change adds back to what is owed, so the copy is
    -- checked against the debt as it stands with neither (DEBT_OVERPAY otherwise refused a correct copy).
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
    FOREACH c IN ARRAY v_changes LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_reversed_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, -c.amount, 0, c.id, p_note);
    END LOOP;
    -- the copy's rounding cap counts the change that goes back with it (another currency, CHANGE GIVEN BACK RULE, 0415;
    -- explicit change edit, 0447): a debt payment's since 0258, a bill payment's since 0275 (CORRECTION CHANGE CAP RULE).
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
        -- CHANGE CURRENCY RULE (0277, 0278, 0447): a new or edited foreign change amount within 1 cent of the extra
        -- above what is left on the bill (or owed on the debt) counts as exactly that extra, matching fn_take_payment
        -- and record_debt_payment so fixing to cross-currency foreign change leaves no 1-cent rounding gap.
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
      -- Each kept change row at the rate its copy will take: its own, or today's when the correction counts again at
      -- today's rate (0274). Not revalued, each change copy keeps its own base (fill_base: same currency and amount),
      -- so its own base counts, also when it was counted exactly (CHANGE CURRENCY RULE, 0277).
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
    -- the change with the copy: a bill payment's as a 'refund', a debt payment's as a 'debt_payment' of the copy's customer.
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
      -- CHANGE GIVEN BACK RULE (0415): any change row in the copy's new currency stays cancelled (never re-inserted as same-currency change).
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
      'settled', v_settled, 'todays_rate', COALESCE(p_revalue, false), 'note', p_note)
      || CASE WHEN v_change_set
              THEN pg_catalog.jsonb_build_object('change', v_change, 'change_currency', v_ccur)
              ELSE '{}'::jsonb END,
      l.o_id_staff, NULL);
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
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint, numeric, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint, numeric, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint, numeric, bigint) TO authenticated;
