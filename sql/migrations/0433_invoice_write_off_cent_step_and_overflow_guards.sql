-- 0433_invoice_write_off_cent_step_and_overflow_guards.sql
-- RUNS ON: both
--
-- WHAT:    1. Extends the foreign-currency cent-step rounding cap in fn_invoice_transaction_fill_base from
--             type = 'payment' to type IN ('payment', 'write_off') (skipping equal-rate pairs), so forgiving
--             the exact remainder of a supplier invoice in another currency settles cleanly instead of failing
--             with OVERPAY.
--          2. Calls fn_check_amount on post-conversion base amounts (and amount_in_invoice_currency on
--             invoice_transaction) in all four fill_base triggers before assigning to NUMERIC(19,3) columns,
--             so a legal amount multiplied by a legal rate raises NUMBER_TOO_BIG instead of raw 22003 overflow.
--          3. Calls fn_check_amount on cumulative reservation totals and profits in fn_reservation_apply_line
--             (matching fn_invoice_apply_stock, 0348), so adding multiple large lines to one bill raises
--             NUMBER_TOO_BIG instead of raw 22003 numeric field overflow.
-- WHY:     An invoice write-off in another currency could not snap a 1-cent rounding step like a payment, and
--          multiplying a large legal amount by a large exchange rate or summing multiple large lines on a bill
--          could hit raw Postgres 22003 instead of NUMBER_TOO_BIG (NUMBER LIMIT RULE).
-- MATCHES: sql/triggers/fn_invoice_transaction_fill_base.sql, sql/triggers/fn_reservation_transaction_fill_base.sql,
--          sql/triggers/fn_expenditure_fill_base.sql, sql/triggers/fn_add_take_money_fill_base.sql,
--          sql/triggers/fn_reservation_apply_line.sql

-- triggers/fn_invoice_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv_cur bigint; v_left numeric; v_inv_rate numeric; v_base numeric; v_inv_amt numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  PERFORM public.fn_check_amount(v_base, 'invoice_transaction', NULL);     -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'invoice_transaction', NULL);
  END IF;
  NEW.amount_in_base_currency := v_base;
  SELECT i.id_currency, i.final_total - i.amount_paid INTO v_inv_cur, v_left
    FROM public.invoice i
   WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice
     FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
  END IF;
  IF NEW.id_currency = v_inv_cur THEN
    NEW.amount_in_invoice_currency := NEW.amount;
  ELSE
    v_inv_rate := public.fn_current_rate(NEW.id_business, v_inv_cur);
    v_inv_amt := public.fn_from_base(v_base, v_inv_rate);
    IF NEW.amount <> 0 AND v_inv_amt = 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the invoice currency', 'invoice_transaction', NULL);
    END IF;
    -- CENT STEP RULE (0244, 0417, 0433): a payment or write-off in another currency (with a different rate)
    -- that one cent less would not cover settles exactly what is left
    IF NEW.type IN ('payment', 'write_off') AND NEW.exchange_rate <> v_inv_rate AND v_left > 0 AND NEW.amount >= 0.01
       AND v_inv_amt > v_left
       AND public.fn_from_base(public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate), v_inv_rate) < v_left THEN
      v_inv_amt := v_left;
    END IF;
    PERFORM public.fn_check_amount(v_inv_amt, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0433)
    NEW.amount_in_invoice_currency := v_inv_amt;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_fill_base() FROM PUBLIC;

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_left numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE; v_rate numeric; v_base numeric;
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
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'reservation_transaction', NULL);
  END IF;
  IF NEW.type = 'payment' THEN
    -- the cap aims at what is left plus the change given back with this payment in another currency, which fn_take_payment
    -- sets for this one row (app.payment_change_base, 0229). Why: aimed at what is left alone, a whole-dollar payment was cut
    -- to the bill and the change then left it short. Example: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500.
    -- 0417: never in the base currency (rate = 1), never when nothing is left (v_left <= 0), never when amount < 0.01.
    SELECT final_total - paid + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0) INTO v_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND NEW.amount >= 0.01
       AND v_base > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      v_base := v_left;
    END IF;
  ELSIF NEW.type IN ('refund', 'debt_payment') AND NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.change_base', true), '') <> '' THEN
    -- CHANGE CURRENCY RULE (0277, debt payments 0278): all the extra back in another currency counts exactly what the bill
    -- or the debt got above what was left (app.change_base, set by fn_take_payment or record_debt_payment for this one row)
    -- when within one cent of it. Example: 20,000 IQD on a 15,000 bill, $3.82 back at 1,310 (5,004.2) counts 5,000, so the
    -- bill is paid exactly 15,000. Before the debt payment branch, which a debt payment's change row would enter first.
    v_left := NULLIF(pg_catalog.current_setting('app.change_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      v_base := -v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    -- the cap aims at what is owed plus the change given back with this debt payment in another currency (0258)
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer)
      + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.exchange_rate <> 1 AND v_owed > 0 AND NEW.amount >= 0.01
       AND v_base > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      v_base := v_owed;
    END IF;
  ELSIF ((NEW.type = 'refund' AND NOT NEW.is_change) OR (NEW.type = 'overpayment' AND NEW.amount < 0))
        AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.refund_base', true), '') <> '' THEN
    -- REFUND CURRENCY RULE (0276, 0424): money handed back in another currency counts exactly what goes back (app.refund_base,
    -- set by fn_refund_money or refund_overpayment for this one row) when it is within one cent of it. Example: 5,000 IQD back
    -- as $3.82 at 1,310 (5,004.2) counts 5,000, so the bill (or its overpayment balance) ends exact.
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

-- triggers/fn_expenditure_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_expenditure_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'expenditure', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  PERFORM public.fn_check_amount(v_base, 'expenditure', NULL);       -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'expenditure', NULL);
  END IF;
  NEW.amount_in_base_currency := v_base;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_expenditure_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_expenditure_fill_base() FROM PUBLIC;

-- triggers/fn_add_take_money_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_add_take_money_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'add_take_money', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  v_base := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  PERFORM public.fn_check_amount(v_base, 'add_take_money', NULL);       -- NUMBER LIMIT RULE (0433), before NUMERIC(19,3) assignment
  IF NEW.amount <> 0 AND v_base = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'add_take_money', NULL);
  END IF;
  NEW.amount_in_base_currency := v_base;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_add_take_money_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_add_take_money_fill_base() FROM PUBLIC;

-- triggers/fn_reservation_apply_line.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_apply_line()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sign integer; v_sell numeric; v_cost numeric; v_dcost numeric; r public.reservation%ROWTYPE;
  dsc public.reservation_discount%ROWTYPE; v_total numeric; v_final numeric;
  v_profit numeric; v_final_profit numeric;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  IF TG_OP = 'UPDATE' AND NOT (OLD.is_deleted = false AND NEW.is_deleted = true) THEN
    -- correct_batch changed price_buy: only the profit moves (the customer pays price_sell)
    v_dcost := pg_catalog.round(NEW.quantity * NEW.price_buy, 3) - pg_catalog.round(OLD.quantity * OLD.price_buy, 3);
    v_profit := r.profit - v_dcost;
    v_final_profit := r.final_profit - v_dcost;
    -- NUMBER LIMIT RULE (0433): guard against cumulative profit overflow when magnitude grows
    IF pg_catalog.abs(v_profit) > pg_catalog.abs(r.profit) THEN PERFORM public.fn_check_amount(v_profit, 'reservation', NEW.id_reservation); END IF;
    IF pg_catalog.abs(v_final_profit) > pg_catalog.abs(r.final_profit) THEN PERFORM public.fn_check_amount(v_final_profit, 'reservation', NEW.id_reservation); END IF;
    UPDATE public.reservation SET profit = v_profit, final_profit = v_final_profit, updated_at = pg_catalog.now()
     WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
    RETURN NULL;
  END IF;
  v_sign := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  v_sell := pg_catalog.round(NEW.quantity * NEW.price_sell, 3);
  v_cost := pg_catalog.round(NEW.quantity * NEW.price_buy, 3);
  SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation;
  v_total := r.total + v_sign * v_sell;
  v_final := public.discount_applied(v_total, dsc.type, dsc.value);
  v_profit := r.profit + v_sign * (v_sell - v_cost);
  v_final_profit := v_final - ((r.total - r.profit) + v_sign * v_cost);
  -- NUMBER LIMIT RULE (0433): each line is within the limit, their sum on one bill may not be
  IF v_sign > 0 THEN
    PERFORM public.fn_check_amount(v_total, 'reservation', NEW.id_reservation);
    PERFORM public.fn_check_amount(v_final, 'reservation', NEW.id_reservation);
    PERFORM public.fn_check_amount(v_profit, 'reservation', NEW.id_reservation);
    PERFORM public.fn_check_amount(v_final_profit, 'reservation', NEW.id_reservation);
  END IF;
  UPDATE public.reservation
     SET total = v_total,
         profit = v_profit,
         final_total = v_final,
         final_profit = v_final_profit,
         updated_at = pg_catalog.now()
   WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_apply_line() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_apply_line() FROM PUBLIC;
