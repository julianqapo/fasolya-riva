-- 0261_one_write_off_permission
--
-- RUNS ON: both
-- WHAT:    One permission writes off: 'corrections' (now named "Write-offs, corrections and refunds"). close_bill's
--          write-off and correct_transaction's write-off of a short payment ask for it instead of 'write_off_bill',
--          which no function checks any more; its access_list row stays (access_permission rows point to it).
-- WHY:     Owner, 2026-12-09: writing off a bill and writing off a customer's debt are the same act, the money never
--          comes. They needed two permissions, so a login refused the first did the second. Example: Omar may not write
--          off his friend's 15,000 bill; he closed it as Ahmed's debt and wrote off Ahmed's debt with 'corrections'.
-- SAFE:    Only the two functions and a permission's name change; same inputs and outputs. A staff member who held only
--          'write_off_bill' can no longer write off until the owner gives them this one (no real business yet: before launch).
-- MATCHES: sql/rpc/close_bill.sql, sql/rpc/correct_transaction.sql, sql/tables/access_list.sql;
--          sql/RULES.md WRITE-OFF PERMISSION RULE, ONE WRITE-OFF PERMISSION RULE

-- tables/access_list.sql (seed row 7's name)
UPDATE public.access_list SET name = '{"en":"Write-offs, corrections and refunds","ar":"الشطب والتصحيحات والاسترجاع","syr":"ܫܒܩܬ̈ܐ، ܬܘܪ̈ܨܐ ܘܦܢܝ̈ܬܐ","ku":"لابردن، ڕاستکردنەوە و گەڕاندنەوەی پارە"}'
 WHERE id = 7 AND code = 'corrections';

-- rpc/close_bill.sql
CREATE OR REPLACE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount numeric DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount numeric DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
  p_debt_amount numeric DEFAULT NULL, p_write_off_amount numeric DEFAULT NULL, p_id_debt_request bigint DEFAULT NULL,
  p_name text DEFAULT NULL, p_debts jsonb DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; r public.reservation%ROWTYPE; v_left numeric; v_base bigint; v_settled jsonb := '{}'::jsonb;
  t public.customer_order_tracking%ROWTYPE; v_debt numeric := 0; v_wo numeric := 0; v_cust bigint; v_list jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'close_bill', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'w', p_settle_way, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'bc', p_id_business_customer, 'rm', p_refund_method,
    'da', p_debt_amount, 'wa', p_write_off_amount, 'dr', p_id_debt_request, 'n', p_name, 'ds', p_debts));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF r.is_discharged THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is already closed', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  v_left := r.final_total - r.paid;

  -- REQUEST VALIDATION RULE: the split amounts belong to 'split' only, each 0 or more, and together exactly what is left
  -- (0229). Why exactly: anything else would close a bill that is not settled, or settle more than it owes.
  IF (p_debt_amount IS NOT NULL OR p_write_off_amount IS NOT NULL OR p_debts IS NOT NULL) AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a debt or write-off amount goes only with the settle way split', 'reservation', p_id_reservation);
  END IF;
  -- SEVERAL ON THE TAB RULE (0253): the people who each take a part on their tab, instead of the one-person inputs; each a
  -- customer or a confirmed request, with an amount (REQUEST VALIDATION RULE: its shape is checked before anything is read)
  IF p_debts IS NOT NULL AND (p_debt_amount IS NOT NULL OR p_id_business_customer IS NOT NULL OR p_id_debt_request IS NOT NULL
       OR p_name IS NOT NULL OR pg_catalog.jsonb_typeof(p_debts) <> 'array' OR pg_catalog.jsonb_array_length(p_debts) NOT BETWEEN 1 AND 50
       OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) e
                   WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR pg_catalog.jsonb_typeof(e -> 'amount') IS DISTINCT FROM 'number'
                      OR (e ? 'id_business_customer') = (e ? 'id_debt_request')
                      OR COALESCE(e ->> 'id_business_customer', e ->> 'id_debt_request') !~ '^[0-9]{1,18}$'
                      OR e ? 'name' AND (NOT e ? 'id_debt_request' OR pg_catalog.jsonb_typeof(e -> 'name') <> 'string'))) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the people on the tab: each a customer or a confirmed request with an amount, 1 to 50, alone',
      'reservation', p_id_reservation);
  END IF;
  IF p_settle_way = 'split' THEN
    v_debt := COALESCE(p_debt_amount, 0); v_wo := COALESCE(p_write_off_amount, 0);
    IF p_debts IS NOT NULL THEN
      IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) e WHERE (e ->> 'amount')::numeric < 0) THEN
        PERFORM public.fn_raise('NEGATIVE_VALUE', 'each part on the tab is more than 0', 'reservation', p_id_reservation);
      ELSIF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) e WHERE (e ->> 'amount')::numeric = 0) THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'each part on the tab is more than 0', 'reservation', p_id_reservation);
      END IF;
      -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): each part, before adding them
      PERFORM public.fn_check_amount((e ->> 'amount')::numeric, 'reservation', p_id_reservation) FROM pg_catalog.jsonb_array_elements(p_debts) e;
      SELECT SUM((e ->> 'amount')::numeric) INTO v_debt FROM pg_catalog.jsonb_array_elements(p_debts) e;
    END IF;
    IF v_debt < 0 OR v_wo < 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'the debt and the write-off are 0 or more', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(v_debt, 'reservation', p_id_reservation);   -- NUMBER LIMIT RULE (0144), before adding them
    PERFORM public.fn_check_amount(v_wo, 'reservation', p_id_reservation);
    IF v_debt + v_wo <> GREATEST(v_left, 0) THEN
      PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: %s left, the debt and write-off make %s', p_id_reservation,
        GREATEST(v_left, 0), v_debt + v_wo), 'reservation', p_id_reservation);
    END IF;
  ELSIF v_left > 0 AND p_settle_way = 'debt' THEN
    v_debt := v_left;
  ELSIF v_left > 0 AND p_settle_way = 'write_off' THEN
    v_wo := v_left;
  END IF;

  -- money typed for a bill with nothing left to pay is refused, never dropped (0257, CLEAR ERRORS): another tablet paid
  -- meanwhile, and closing would leave the money handed over unrecorded. Example: Omar records Sara's 45,000; at the same
  -- second Lana takes Ali's 45,000 cash for the same bill and taps Close: refused, so she gives Ali his money back.
  IF p_amount > 0 AND v_left <= 0 THEN
    PERFORM public.fn_raise('BILL_ALREADY_PAID', pg_catalog.format('bill %s is already paid (left %s): the money typed was not taken',
      p_id_reservation, v_left), 'reservation', p_id_reservation);
  END IF;
  IF v_left > 0 AND p_settle_way = 'payment' THEN
    v_settled := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency,
      p_payment_method, p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note);
  ELSIF v_left > 0 AND p_settle_way IS DISTINCT FROM 'debt' AND p_settle_way IS DISTINCT FROM 'write_off'
        AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how the rest is settled: payment, debt, write_off or split', 'reservation', p_id_reservation);
  END IF;
  -- DEBT CONFIRMED FIRST RULE (0235): a debt on a customer with the app comes from the request they confirmed, and only
  -- from it; a name is typed only for that customer's new row
  IF p_id_debt_request IS NOT NULL AND (v_debt = 0 OR p_id_business_customer IS NOT NULL)
     OR p_name IS NOT NULL AND p_id_debt_request IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt request goes alone with a debt, a name only with it', 'reservation', p_id_reservation);
  END IF;
  -- each person's part on their tab, with every check of DEBT RULE and DEBT CONFIRMED FIRST RULE (fn_close_debt)
  IF p_debts IS NOT NULL THEN
    v_list := public.fn_close_debts(l.o_id_business, l.o_id_staff, p_id_reservation, v_base, p_debts, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('debt', v_debt, 'debts', v_list);
  ELSIF v_debt > 0 THEN
    v_cust := public.fn_close_debt(l.o_id_business, l.o_id_staff, p_id_reservation, v_base, p_id_business_customer, p_id_debt_request,
      p_name, v_debt, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('debt', v_debt, 'id_business_customer', v_cust);
  END IF;
  IF v_wo > 0 THEN
    -- ONE WRITE-OFF PERMISSION (0261): 'corrections', the one that also writes off a customer's debt (write_off_debt)
    IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections') THEN
      PERFORM public.fn_raise('NO_PERMISSION', 'permission corrections needed to write off', 'staff', l.o_id_staff);
    END IF;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a write-off needs a note saying why', 'reservation', p_id_reservation);
    END IF;
  END IF;
  IF v_wo > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'write_off', v_wo, 0, l.o_id_staff, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('write_off', v_wo);
  END IF;
  IF v_left < 0 THEN
    -- CASH BACK RULE: cash given back at closing is at most the cash that came in on this bill (in the base currency;
    -- change rows and cancellations count, they are cash rows too). Card or transfer money never leaves the drawer.
    IF COALESCE(p_refund_method, 'cash') = 'cash' AND -v_left > COALESCE((SELECT SUM(amount_in_base_currency)
         FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
          AND type IN ('payment', 'refund') AND payment_method = 'cash'), 0) THEN
      PERFORM public.fn_raise('CASH_BACK_TOO_BIG', pg_catalog.format('bill %s: %s would go back in cash, more than the cash paid on it',
        p_id_reservation, -v_left), 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'refund', COALESCE(p_refund_method, 'cash'), v_left, 0, l.o_id_staff, 'paid above the total');
    v_settled := pg_catalog.jsonb_build_object('refund', -v_left);
  END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  -- more money than the bill (a payment with no change typed and the change not kept) has its own code (0256, CLEAR
  -- ERRORS): it is not unpaid. Example: 50,000 cash on a 45,000 bill; type the 5,000 change, or keep it as a tip
  IF r.paid > r.final_total THEN
    PERFORM public.fn_raise('PAID_TOO_MUCH', pg_catalog.format('bill %s: total %s, paid %s: type the change or keep it as a tip',
      r.id, r.final_total, r.paid), 'reservation', r.id);
  ELSIF r.paid <> r.final_total THEN
    PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: total %s, settled %s', r.id, r.final_total, r.paid), 'reservation', r.id);
  END IF;

  SELECT * INTO t FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation FOR UPDATE;
  IF FOUND THEN
    IF t.status = 'preparing' THEN
      PERFORM public.fn_raise('ORDER_NOT_READY', 'the order is still being prepared', 'customer_order_tracking', t.id);
    ELSIF t.status = 'done' AND t.order_type = 'takeaway' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'picked_up');
    ELSIF t.status = 'done' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'shipping');
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    ELSIF t.status = 'shipping' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    END IF;
  END IF;

  PERFORM public.discharge_reservation(l.o_id_business, p_id_reservation);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'is_discharged', pg_catalog.jsonb_build_object('old_value', false, 'new_value', true), 'settled', v_settled), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'settled', v_settled));
END
$$;
ALTER FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb) TO authenticated;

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
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;
    -- a currency the owner turned off has its own answer (0260, CLEAR ERRORS): the row's own currency may be off since. Example:
    -- a $50 card payment, dollars turned off, then fixed to cash: "currency not found" sent the manager looking for dollars
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('CURRENCY_INACTIVE', 'this currency is turned off: turn it on again in Settings to correct this row', 'currency', v_cur);
    END IF;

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
        -- ONE WRITE-OFF PERMISSION (0261): 'corrections', which this whole function already needs, covers the write-off too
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
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb) TO authenticated;
