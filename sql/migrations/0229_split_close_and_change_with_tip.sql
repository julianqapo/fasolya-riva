-- 0229_split_close_and_change_with_tip
--
-- RUNS ON: both
-- WHAT:    1. close_bill takes the settle way 'split' with two new inputs, p_debt_amount and p_write_off_amount: what is left
--             goes partly on a business customer's debt and is partly written off, the two together exactly what is left
--             (else BILL_UNPAID). The payments come before, each through record_payment. The old ways stay as they were.
--          2. fn_take_payment: "keep the change" may now come with change given back ("give 200 back, keep the rest"):
--             the payment covers what is left plus the change, the rest of what was handed over is the tip.
--          3. The payment's rounding cap (trg_reservation_transaction_fill_base) aims at what is left plus the change given
--             back in another currency (app.payment_change_base, set by fn_take_payment for that one row).
-- WHY:     The Bill page's Close window settles a bill with any mix: payments in any currency with change or a tip, a
--          customer's debt and a write-off (owner, 2026-12-05). Example: a 100,000 bill: Sara pays $50 and keeps 500 IQD
--          as a tip, Omar pays 20,000 by card, 10,000 goes on Omar's debt and 5,000 is written off. Before, the rest went
--          all on a debt or all written off, and a whole-dollar payment with IQD change was cut to the bill by the cap,
--          so the bill came out short: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500, BILL_UNPAID.
-- SAFE:    close_bill's new inputs have defaults, so a shop PC on the version before still sends its old calls (Going
--          back). No table changes; no row is touched.
-- MATCHES: sql/rpc/close_bill.sql, sql/rpc/fn_take_payment.sql, sql/triggers/fn_reservation_transaction_fill_base.sql;
--          sql/RULES.md TIP RULE, CHANGE GIVEN BACK RULE, close_bill
DROP FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text);

-- rpc/close_bill.sql
CREATE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount bigint DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount bigint DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount bigint DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
  p_debt_amount bigint DEFAULT NULL, p_write_off_amount bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; r public.reservation%ROWTYPE; v_left bigint; v_base bigint; v_settled jsonb := '{}'::jsonb;
  c public.business_customer%ROWTYPE; t public.customer_order_tracking%ROWTYPE; v_debt bigint := 0; v_wo bigint := 0;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'close_bill', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'w', p_settle_way, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'bc', p_id_business_customer, 'rm', p_refund_method,
    'da', p_debt_amount, 'wa', p_write_off_amount));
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
  IF (p_debt_amount IS NOT NULL OR p_write_off_amount IS NOT NULL) AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a debt or write-off amount goes only with the settle way split', 'reservation', p_id_reservation);
  END IF;
  IF p_settle_way = 'split' THEN
    v_debt := COALESCE(p_debt_amount, 0); v_wo := COALESCE(p_write_off_amount, 0);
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

  IF v_left > 0 AND p_settle_way = 'payment' THEN
    v_settled := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency,
      p_payment_method, p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note);
  ELSIF v_left > 0 AND p_settle_way IS DISTINCT FROM 'debt' AND p_settle_way IS DISTINCT FROM 'write_off'
        AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how the rest is settled: payment, debt, write_off or split', 'reservation', p_id_reservation);
  END IF;
  IF v_debt > 0 THEN
    SELECT * INTO c FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
    END IF;
    IF NOT c.is_active OR c.is_deleted THEN
      PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', c.id), 'business_customer', c.id);
    END IF;
  END IF;
  IF v_wo > 0 THEN
    IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
      PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
    END IF;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a write-off needs a note saying why', 'reservation', p_id_reservation);
    END IF;
  END IF;
  IF v_debt > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_business_customer, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt', v_debt, 0, c.id, l.o_id_staff, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('debt', v_debt, 'id_business_customer', c.id);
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
  IF r.paid <> r.final_total THEN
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
ALTER FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text, bigint, bigint) TO authenticated;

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

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pay_dec integer; v_base_dec integer; v_left bigint; v_owed bigint; o public.reservation_transaction%ROWTYPE;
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
  SELECT ci.decimal_places, cb.decimal_places INTO v_pay_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = NEW.id_currency;
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate, v_pay_dec, v_base_dec);
  IF NEW.type = 'payment' THEN
    -- the cap aims at what is left plus the change given back with this payment in another currency, which fn_take_payment
    -- sets for this one row (app.payment_change_base, 0229). Why: aimed at what is left alone, a whole-dollar payment was cut
    -- to the bill and the change then left it short. Example: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500.
    SELECT final_total - paid + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::bigint, 0) INTO v_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    IF NEW.amount_in_base_currency > v_left
       AND public.fn_to_base(NEW.amount - 1, NEW.exchange_rate, v_pay_dec, v_base_dec) < v_left THEN
      NEW.amount_in_base_currency := v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer);
    IF NEW.amount_in_base_currency > v_owed
       AND public.fn_to_base(NEW.amount - 1, NEW.exchange_rate, v_pay_dec, v_base_dec) < v_owed THEN
      NEW.amount_in_base_currency := v_owed;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;
