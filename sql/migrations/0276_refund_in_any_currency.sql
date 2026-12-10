-- 0276_refund_in_any_currency
--
-- RUNS ON: both
-- WHAT:    Money handed back to a customer is saved in the currency staff chose, any active one of the business, not
--          always in the base currency (REFUND CURRENCY RULE): fn_refund_money saves the one 'refund' row, at the owner's
--          rate, the smallest amount in steps of 0.01 worth at least what goes back, and the bill counts exactly what goes
--          back (app.refund_base, read by trg_reservation_transaction_fill_base). refund_bill, return_items,
--          correct_transaction and close_bill take p_refund_id_currency (DEFAULT NULL = the base currency, as before, for an
--          app one version back); fn_money_back passes it on and says what was handed over (refund_money).
-- WHY:     A guest who paid in dollars, or a drawer with dollars, could only get dinars back on the record. Example: a
--          5,000 dish cancelled after paying; the cashier hands back $3.82; the record said 5,000 IQD out of the dinar
--          drawer, so both drawers were off at night.
-- SAFE:    New inputs last, with defaults, so an app one version back still works; the old signatures are dropped and
--          created again with the new input (the same as 0253). Saved rows keep their values.
-- MATCHES: sql/rpc/fn_refund_money.sql; sql/rpc/fn_money_back.sql; sql/rpc/refund_bill.sql; sql/rpc/return_items.sql;
--          sql/rpc/correct_transaction.sql; sql/rpc/close_bill.sql; sql/triggers/fn_reservation_transaction_fill_base.sql;
--          sql/RULES.md REFUND CURRENCY RULE

-- rpc/fn_refund_money.sql
CREATE FUNCTION public.fn_refund_money(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_base numeric,
  p_method public.payment_method, p_id_currency bigint, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_cur bigint; v_base boolean; v_amount numeric;
BEGIN
  SELECT id, is_base INTO v_cur, v_base FROM public.currency
   WHERE id_business = p_id_business AND is_active AND (id = p_id_currency OR p_id_currency IS NULL AND is_base);
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  -- in another currency: the smallest amount in steps of 0.01 worth at least p_base (the customer never gets less), the
  -- same step as a payment's (fn_take_payment, 0273); the 0.0005 keeps a value that is already a whole cent from one more
  v_amount := CASE WHEN v_base THEN p_base
                   ELSE GREATEST(pg_catalog.ceil((p_base - 0.0005) / public.fn_current_rate(p_id_business, v_cur) * 100) / 100, 0.01) END;
  PERFORM pg_catalog.set_config('app.refund_base', p_base::text, true);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_staff, note)
  VALUES (p_id_business, p_id_reservation, v_cur, 1, 'refund', p_method, -v_amount, 0, p_id_staff, p_note);
  PERFORM pg_catalog.set_config('app.refund_base', '', true);
  RETURN pg_catalog.jsonb_build_object('amount', v_amount, 'id_currency', v_cur);
END
$$;
ALTER FUNCTION public.fn_refund_money(bigint, bigint, bigint, numeric, public.payment_method, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_refund_money(bigint, bigint, bigint, numeric, public.payment_method, bigint, text) FROM PUBLIC;

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_left numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE; v_rate numeric;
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
  -- handed over at; only a change of currency takes today's. Example: $11.46 paid a 15,000 bill at 1,310; the dollar is now
  -- 1,320; fixed to $11.45, today's rate made it 15,114 and refunded 114 when the guest was really 0.5 short.
  NEW.exchange_rate := COALESCE(v_rate, public.fn_current_rate(NEW.id_business, NEW.id_currency));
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
  ELSIF NEW.type = 'refund' AND NOT NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.refund_base', true), '') <> '' THEN
    -- REFUND CURRENCY RULE (0276): money handed back in another currency counts exactly what goes back (app.refund_base, set
    -- by fn_refund_money for this one row) when it is within one cent of it. Example: 5,000 IQD back as $3.82 at 1,310
    -- (5,004.2) counts 5,000, so the bill ends balanced.
    v_left := NULLIF(pg_catalog.current_setting('app.refund_base', true), '')::numeric;
    IF public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      NEW.amount_in_base_currency := -v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;


-- rpc/fn_money_back.sql
DROP FUNCTION public.fn_money_back(bigint, bigint, bigint, numeric, public.payment_method, text, jsonb);
CREATE FUNCTION public.fn_money_back(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
  p_refund_way public.payment_method, p_note text, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_rest numeric := COALESCE(p_amount, 0); v_base bigint; v_take numeric; v_owes numeric; v_in numeric; v_id bigint;
  d record; e jsonb; v_debts jsonb := '[]'::jsonb; r1 numeric := 0; r2 numeric := 0; r3 numeric := 0; v_money jsonb;
BEGIN
  IF v_rest <= 0 THEN
    RETURN pg_catalog.jsonb_build_object('debt', 0, 'debts', '[]'::jsonb, 'write_off', 0, 'forgiven', 0, 'refund', 0, 'refund_money', NULL);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  -- everyone on this bill's tab (their 'debt' rows on it add up to more than 0), locked now in id order: bill → customer
  PERFORM 1 FROM public.business_customer WHERE id_business = p_id_business AND id IN (
    SELECT id_business_customer FROM public.reservation_transaction
     WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'debt'
     GROUP BY id_business_customer HAVING SUM(amount_in_base_currency) > 0)
   ORDER BY id FOR UPDATE;

  -- 1. WHAT THEY STILL OWE on this bill
  IF p_debts IS NULL THEN   -- everyone, the first put on the tab first
    FOR d IN SELECT t.id_business_customer AS id, b.debt FROM (
               SELECT id_business_customer, MIN(id) AS first FROM public.reservation_transaction
                WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'debt'
                GROUP BY id_business_customer HAVING SUM(amount_in_base_currency) > 0) t
               JOIN public.business_customer b ON b.id_business = p_id_business AND b.id = t.id_business_customer
              ORDER BY t.first LOOP
      EXIT WHEN v_rest <= 0;
      v_take := LEAST(v_rest, public.fn_bill_open_debt(p_id_business, p_id_reservation, d.id), d.debt);
      IF v_take > 0 THEN
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
          id_business_customer, id_staff, note)
        VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, d.id, p_id_staff, p_note);
        v_debts := v_debts || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('id_business_customer', d.id, 'amount', v_take));
        r1 := r1 + v_take; v_rest := v_rest - v_take;
      END IF;
    END LOOP;
  ELSE   -- SEVERAL ON THE TAB RULE (0253): whose tab and how much, as staff chose
    IF pg_catalog.jsonb_typeof(p_debts) <> 'array' OR pg_catalog.jsonb_array_length(p_debts) > 50
       OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) x
                   WHERE pg_catalog.jsonb_typeof(x) <> 'object' OR COALESCE(x ->> 'id_business_customer', '') !~ '^[0-9]{1,18}$'
                      OR CASE WHEN NOT x ? 'amount' THEN false WHEN pg_catalog.jsonb_typeof(x -> 'amount') <> 'number' THEN true
                              ELSE (x ->> 'amount')::numeric <= 0 END)
       OR (SELECT COUNT(DISTINCT x ->> 'id_business_customer') FROM pg_catalog.jsonb_array_elements(p_debts) x) <> pg_catalog.jsonb_array_length(p_debts) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'whose tab and how much: each person once, an amount above 0 or none', 'reservation', p_id_reservation);
    END IF;
    -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): each part typed, before adding them
    PERFORM public.fn_check_amount((x ->> 'amount')::numeric, 'reservation', p_id_reservation) FROM pg_catalog.jsonb_array_elements(p_debts) x WHERE x ? 'amount';
    IF COALESCE((SELECT SUM((x ->> 'amount')::numeric) FROM pg_catalog.jsonb_array_elements(p_debts) x WHERE x ? 'amount'), 0) > v_rest THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'more would come off the tabs than goes back', 'reservation', p_id_reservation);
    END IF;
    -- the parts typed first, exactly; then each person without an amount, in the order staff listed them, as much as they
    -- still owe of what is left. Why: the window of items back or of a payment fixed cannot know the amount before the
    -- database works it out. Example: 12,000 goes back, Omar 2,000 typed and Ali listed alone: Omar 2,000, Ali up to 10,000.
    FOR e IN SELECT x FROM pg_catalog.jsonb_array_elements(p_debts) WITH ORDINALITY AS a(x, n) ORDER BY NOT x ? 'amount', n LOOP
      v_id := (e ->> 'id_business_customer')::bigint;
      IF COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                     AND id_reservation = p_id_reservation AND id_business_customer = v_id AND type = 'debt'), 0) <= 0 THEN
        PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s is not on bill %s''s tab', v_id, p_id_reservation), 'business_customer', v_id);
      END IF;
      SELECT debt INTO v_owes FROM public.business_customer WHERE id_business = p_id_business AND id = v_id;
      v_owes := LEAST(public.fn_bill_open_debt(p_id_business, p_id_reservation, v_id), v_owes);
      IF NOT e ? 'amount' THEN
        v_take := LEAST(v_rest, v_owes);
        CONTINUE WHEN v_take <= 0;
      ELSE
        v_take := (e ->> 'amount')::numeric;
        IF v_take > v_owes THEN
          PERFORM public.fn_raise('BILL_CHANGED', pg_catalog.format('customer %s owes less than %s on bill %s now', v_id, v_take, p_id_reservation),
            'business_customer', v_id);
        END IF;
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, v_id, p_id_staff, p_note);
      v_debts := v_debts || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('id_business_customer', v_id, 'amount', v_take));
      r1 := r1 + v_take; v_rest := v_rest - v_take;
    END LOOP;
  END IF;

  -- 2. WHAT THE OWNER FORGAVE ON THIS BILL
  v_take := LEAST(v_rest, COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction
                                     WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'write_off'), 0));
  IF v_take > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_base, 1, 'write_off', -v_take, 0, p_id_staff, p_note);
    r2 := v_take; v_rest := v_rest - v_take;
  END IF;

  -- 3. WHAT WAS FORGIVEN OF EACH ONE'S DEBT ON THIS BILL, the first put on the tab first: it never came in, so it never goes out
  FOR d IN SELECT t.id_business_customer AS id, b.is_deleted FROM (
             SELECT id_business_customer, MIN(id) AS first FROM public.reservation_transaction
              WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'debt'
              GROUP BY id_business_customer HAVING SUM(amount_in_base_currency) > 0) t
             JOIN public.business_customer b ON b.id_business = p_id_business AND b.id = t.id_business_customer
            ORDER BY t.first LOOP
    EXIT WHEN v_rest <= 0;
    v_take := LEAST(v_rest,
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = d.id AND type = 'debt_write_off'), 0),
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = d.id AND type = 'debt'), 0));
    IF v_take > 0 THEN
      -- DEBT RULE: the negative debt_write_off below raises their debt before the negative debt lowers it, and a removed
      -- customer may never owe (business_customer_removed_no_debt_check); say why instead of a raw error (CLEAR ERRORS, 0252)
      IF d.is_deleted THEN
        PERFORM public.fn_raise('CUSTOMER_REMOVED', 'this customer was removed: their debt can no longer change', 'reservation', p_id_reservation);
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt_write_off', -v_take, 0, d.id, p_id_staff, p_note);
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, d.id, p_id_staff, p_note);
      r3 := r3 + v_take; v_rest := v_rest - v_take;
    END IF;
  END LOOP;

  -- 4. THE REST AS MONEY, never more than the money that really came in on this bill
  IF v_rest > 0 THEN
    IF p_refund_way IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'choose how the money goes back', 'reservation', p_id_reservation); END IF;
    SELECT COALESCE(SUM(amount_in_base_currency), 0) INTO v_in FROM public.reservation_transaction
     WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type IN ('payment', 'refund', 'debt_payment');
    IF v_rest > v_in THEN
      PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: %s would go back as money, only %s came in; take the rest off the tab',
        p_id_reservation, v_rest, GREATEST(v_in, 0)), 'reservation', p_id_reservation);
    END IF;
    -- REFUND CURRENCY RULE (0276): in the currency staff chose
    v_money := public.fn_refund_money(p_id_business, p_id_staff, p_id_reservation, v_rest, p_refund_way, p_refund_id_currency, p_note);
  END IF;
  RETURN pg_catalog.jsonb_build_object('debt', r1, 'debts', v_debts, 'write_off', r2, 'forgiven', r3, 'refund', v_rest, 'refund_money', v_money);
END
$$;
ALTER FUNCTION public.fn_money_back(bigint, bigint, bigint, numeric, public.payment_method, text, jsonb, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_money_back(bigint, bigint, bigint, numeric, public.payment_method, text, jsonb, bigint) FROM PUBLIC;

-- rpc/refund_bill.sql
DROP FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text, jsonb);
CREATE FUNCTION public.refund_bill(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_refund_way public.payment_method, p_note text,
  p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; r public.reservation%ROWTYPE; v_back jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'refund_bill',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'a', p_amount, 'w', p_refund_way, 'ds', p_debts, 'rc', p_refund_id_currency));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF NOT r.is_discharged OR p_amount IS NULL OR p_amount <= 0 OR p_amount > r.final_total THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'refund_bill is for a closed bill, at most its total; an open bill gets a discount', 'reservation', p_id_reservation);
  END IF;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (trg_reservation_discount_guard)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
  VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, 'amount', (r.total - r.final_total) + p_amount)
  ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = 'amount', value = EXCLUDED.value, id_staff = EXCLUDED.id_staff;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_refund_way, p_note, p_debts, p_refund_id_currency);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'refund_bill', p_amount, 'money_back', v_back, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text, jsonb, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text, jsonb, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text, jsonb, bigint) TO authenticated;

-- rpc/return_items.sql
DROP FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text, jsonb);
CREATE FUNCTION public.return_items(p_request_key uuid, p_id_reservation bigint, p_items jsonb, p_back_to_stock boolean,
  p_refund_way public.payment_method, p_note text, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; it jsonb; v_line bigint; v_qty numeric; v_total numeric; v_keep numeric; v_take numeric;
  row_ record; v_new bigint; v_parent bigint; r public.reservation%ROWTYPE; v_back jsonb;
  v_old_total numeric; v_dsc_old numeric; v_dsc_new numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'return_items',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_items, 'b', p_back_to_stock, 'w', p_refund_way, 'ds', p_debts, 'rc', p_refund_id_currency));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT total INTO v_old_total FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back', 'reservation', p_id_reservation);
  END IF;
  -- REQUEST VALIDATION RULE (0193): each item an object with a whole-number line and a number quantity; before 0193 a line
  -- written as text failed with a raw error ("Something went wrong") instead of saying what is wrong
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_items) e
              WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR COALESCE(e ->> 'id_reservation_order', '') !~ '^[0-9]{1,18}$'
                 OR pg_catalog.jsonb_typeof(e -> 'quantity') IS DISTINCT FROM 'number') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back, each with how many', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id IN (
     SELECT ro.id_product FROM public.reservation_order ro
      WHERE ro.id_business = l.o_id_business AND ro.id_reservation = p_id_reservation AND ro.parent_order_id IS NULL
        AND ro.id IN (SELECT (e ->> 'id_reservation_order')::bigint FROM pg_catalog.jsonb_array_elements(p_items) e))
   ORDER BY p.id FOR UPDATE;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (its line and discount guards)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  FOR it IN SELECT * FROM pg_catalog.jsonb_array_elements(p_items) LOOP
    v_line := (it ->> 'id_reservation_order')::bigint;
    v_qty := (it ->> 'quantity')::numeric;
    PERFORM public.fn_check_quantity(v_qty, 'reservation_order', v_line);   -- NUMBER LIMIT RULE (0144)
    PERFORM 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) ORDER BY id FOR UPDATE;
    SELECT SUM(quantity) INTO v_total FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) AND NOT is_deleted
       AND EXISTS (SELECT 1 FROM public.reservation_order p WHERE p.id_business = l.o_id_business AND p.id = v_line AND p.parent_order_id IS NULL AND NOT p.is_deleted);
    IF v_total IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('line %s not found on this bill', v_line), 'reservation_order', v_line); END IF;
    IF v_qty IS NULL OR v_qty <= 0 OR v_qty > v_total THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s holds %s', v_line, v_total), 'reservation_order', v_line);
    END IF;
    v_keep := v_total - v_qty;
    -- the whole line leaves the bill; its stock goes back (or, for a full return of used goods, stays out as damage)
    UPDATE public.reservation_order SET is_deleted = true, is_wasted = (v_keep = 0 AND NOT COALESCE(p_back_to_stock, true)),
           deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = v_line;
    v_parent := NULL;
    FOR row_ IN SELECT * FROM public.reservation_order WHERE id_business = l.o_id_business AND (id = v_line OR parent_order_id = v_line) ORDER BY id LOOP
      v_take := LEAST(v_keep, row_.quantity);
      IF v_take > 0 THEN   -- the kept units go back on the bill from the same batch, at that batch's own cost
        INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note, customer_number,
          id_staff, id_customer, id_product_prep, id_product_finish, parent_order_id, is_printed, id_menu, id_reservation_gift_receiver)
        VALUES (l.o_id_business, p_id_reservation, row_.id_product, v_take, row_.price_buy, row_.price_sell, row_.note, row_.customer_number,
          row_.id_staff, row_.id_customer, row_.id_product_prep, row_.id_product_finish, v_parent, true, row_.id_menu, row_.id_reservation_gift_receiver)
        RETURNING id INTO v_new;
        v_parent := COALESCE(v_parent, v_new);
        IF row_.id_product_finish IS NOT NULL THEN
          INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order)
          VALUES (l.o_id_business, row_.id_product_finish, 'sold', v_take, v_new);
        END IF;
        v_keep := v_keep - v_take;
      END IF;
      IF v_qty < v_total AND NOT COALESCE(p_back_to_stock, true) AND row_.id_product_finish IS NOT NULL AND row_.quantity - v_take > 0 THEN
        INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff, note)
        VALUES (l.o_id_business, row_.id_product_finish, 'damaged', row_.quantity - v_take, row_.id, l.o_id_staff, 'returned used or broken');
      END IF;
    END LOOP;
  END LOOP;
  -- RETURN DISCOUNT RULE: a fixed discount was given for the items bought together, so it shrinks by the bill's share
  -- (at least 0.001, the table refuses 0; MONEY IS A NUMBER RULE, 0244); a bill that is now 0 keeps it, it is 0 either way. A percent discount already shrinks.
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.total > 0 AND r.total < v_old_total THEN
    SELECT value INTO v_dsc_old FROM public.reservation_discount
     WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation AND type = 'amount';
    IF FOUND THEN
      UPDATE public.reservation_discount
         SET value = GREATEST(pg_catalog.round(v_dsc_old * r.total / v_old_total, 3), 0.001)
       WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
      RETURNING value INTO v_dsc_new;
      SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  -- OPEN BILL RULE: a deposit is a payment. Giving back paid − final_total here would hand it out while the guest is still here.
  IF r.is_discharged THEN
    v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, GREATEST(r.paid - r.final_total, 0), p_refund_way, p_note, p_debts, p_refund_id_currency);
  ELSE
    v_back := pg_catalog.jsonb_build_object('debt', 0, 'write_off', 0, 'forgiven', 0, 'refund', 0, 'refund_money', NULL);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'return_items', p_items, 'back_to_stock', p_back_to_stock, 'money_back', v_back, 'note', p_note)
    || CASE WHEN v_dsc_new IS NOT NULL THEN pg_catalog.jsonb_build_object('discount',
         pg_catalog.jsonb_build_object('old_value', v_dsc_old, 'new_value', v_dsc_new)) ELSE '{}'::jsonb END, l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text, jsonb, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text, jsonb, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text, jsonb, bigint) TO authenticated;

-- rpc/correct_transaction.sql
DROP FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean);
CREATE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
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
    -- the copy's rounding cap counts the change that goes back again with it, as a new payment's does (app.payment_change_base):
    -- a debt payment's since 0258, a bill payment's since 0275 (CORRECTION CHANGE CAP RULE). Each change at the rate its copy
    -- will take: its own, or today's when the correction counts again at today's rate (0274). Example: $20 (26,200) for a
    -- 15,000 bill with 11,195 back, saved as $200 and fixed to $20: the copy counted 26,200 and the bill 15,005; now 26,195.
    SELECT COALESCE(SUM(public.fn_to_base(-x.amount, CASE WHEN COALESCE(p_revalue, false)
                                                          THEN public.fn_current_rate(l.o_id_business, x.id_currency)
                                                          ELSE x.exchange_rate END)), 0)
      INTO v_cbase FROM pg_catalog.unnest(v_changes) x;
    PERFORM pg_catalog.set_config('app.payment_change_base', CASE WHEN o.type IN ('payment', 'debt_payment') THEN v_cbase::text ELSE '' END, true);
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

-- rpc/close_bill.sql
DROP FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb);
CREATE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount numeric DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount numeric DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
  p_debt_amount numeric DEFAULT NULL, p_write_off_amount numeric DEFAULT NULL, p_id_debt_request bigint DEFAULT NULL,
  p_name text DEFAULT NULL, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL)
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
    'da', p_debt_amount, 'wa', p_write_off_amount, 'dr', p_id_debt_request, 'n', p_name, 'ds', p_debts, 'rc', p_refund_id_currency));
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
    -- REFUND CURRENCY RULE (0276): in the currency staff chose; the cash check above is in the base currency, by value
    v_settled := pg_catalog.jsonb_build_object('refund', -v_left, 'refund_money', public.fn_refund_money(l.o_id_business, l.o_id_staff,
      p_id_reservation, -v_left, COALESCE(p_refund_method, 'cash'), p_refund_id_currency, 'paid above the total'));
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
ALTER FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb, bigint) TO authenticated;
