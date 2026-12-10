-- fn_money_back(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
--   p_refund_way public.payment_method, p_note text, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   MONEY BACK (CORRECTIONS): gives back p_amount of a bill in the base currency, in this order, each step
--            taking the smallest of what is still to go back and its own limit: 1. off what the people on the bill's tab
--            still owe on this bill (a negative 'debt' row each): everyone, the first put on the tab first, or, with
--            p_debts, only whom staff chose and how much (SEVERAL ON THE TAB RULE, 0253); 2. off the bill's write-offs (a
--            negative 'write_off'); 3. off what was forgiven of each one's debt on this bill (a negative 'debt_write_off' and
--            a negative 'debt'); 4. the rest as a 'refund' by the method chosen, in the currency chosen (fn_refund_money,
--            REFUND CURRENCY RULE, 0276), never more than the money that really came
--            in on this bill (its payments and refunds, and what was paid back of its debts). Money that never came in is
--            never paid out. (Before 0253 steps 1 and 3 looked only at the first person on the tab. Example: Ali 40,000 and
--            Omar 10,000 on table 5's tab, 50,000 given back: Ali's 40,000 came off, Omar was forgotten, and 10,000 left the
--            drawer while Omar still owed 10,000.)
-- INPUTS:    the business and staff (from the caller's login), the bill, the amount to give back, the refund method, a note;
--            p_debts: whose tab and how much, [{"id_business_customer", "amount"}] (base currency), 0 to 50, or NULL for
--            everyone on the tab; a person without "amount" gives as much as they still owe of what is left, after the parts typed;
--            p_refund_id_currency: the currency the money goes back in (NULL = the base currency, 0276)
-- OUTPUT:    {"debt": x, "debts": [{"id_business_customer", "amount"}], "write_off": y, "forgiven": z, "refund": r (base currency),
--            "refund_money": {"amount", "id_currency"} handed over, or null when no money goes back (0276)}
-- TABLES:    business_customer (lock), currency (read), reservation_transaction (read, insert)
-- LOCKS:     the caller already holds the bill FOR UPDATE; everyone on the bill's tab FOR UPDATE in id order (bill → customer)
-- CHECKS:    amount >= 0; p_debts: a list, each person once, of this bill's tab (NOT_FOUND), an amount above 0 (INVALID_VALUE),
--            or none, together at most what goes back (INVALID_VALUE), each at most what they still owe on this bill (BILL_CHANGED:
--            they paid some back meanwhile); a refund method when money goes back (INVALID_VALUE); the money back at most
--            what came in (REFUND_MORE_THAN_PAID; the table holds it too, trg_reservation_transaction_refund_cap); step 3 on a
--            removed customer (CUSTOMER_REMOVED, 0252: its first row would give them a debt for a moment, which their table
--            refuses; before 0252 that showed "Something went wrong")
-- CALLED BY: refund_bill, return_items, correct_transaction
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    INVALID_VALUE, NOT_FOUND, BILL_CHANGED, RATE_MISSING (fn_refund_money), REFUND_MORE_THAN_PAID, CUSTOMER_REMOVED, INSUFFICIENT_FUNDS (by trigger), NUMBER_TOO_BIG, AMOUNT_DECIMALS (a tab's amount: fn_check_amount)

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
