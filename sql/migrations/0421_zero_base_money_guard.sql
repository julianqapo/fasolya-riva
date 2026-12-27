-- 0421_zero_base_money_guard
--
-- RUNS ON: both
-- WHAT:    1) Makes the base-amount sign CHECK constraint symmetric on all four money tables (reservation_transaction,
--             invoice_transaction, expenditure, add_take_money) so negative rows allow amount_in_base_currency <= 0
--             just as positive rows allow >= 0 (ensuring any legacy 0-base row can be reversed cleanly).
--          2) Refuses any new non-zero money entry whose converted base amount rounds to 0.000 (or whose converted
--             invoice-currency settlement rounds to 0.000 on invoice_transaction) with INVALID_VALUE inside the four
--             _fill_base triggers.
-- WHY:     Previously, a small positive amount in a weak foreign currency (e.g. 0.50 IQD on a USD-base business, or
--          40 LBP) rounded to 0.000 base and succeeded on INSERT — adding cash to the drawer while crediting 0 to the
--          bill — and then could never be cancelled or withdrawn because negative amounts required base < 0 (raw
--          check_violation), permanently trapping the balance and blocking currency deactivation. Likewise, paying a
--          strong-currency supplier invoice with a tiny weak-currency amount left cash out of the drawer with 0 credit.
-- SAFE:    Widens the four CHECK constraints (always passes existing rows) and replaces the four _fill_base trigger
--          functions with unchanged signatures; no saved rows change.
-- MATCHES: sql/tables/reservation_transaction.sql; sql/tables/invoice_transaction.sql; sql/tables/expenditure.sql;
--          sql/tables/add_take_money.sql; sql/triggers/fn_reservation_transaction_fill_base.sql;
--          sql/triggers/fn_invoice_transaction_fill_base.sql; sql/triggers/fn_expenditure_fill_base.sql;
--          sql/triggers/fn_add_take_money_fill_base.sql; sql/RULES.md ROUNDING RULE

-- tables/reservation_transaction.sql
ALTER TABLE public.reservation_transaction DROP CONSTRAINT reservation_transaction_base_sign_check;
ALTER TABLE public.reservation_transaction ADD CONSTRAINT reservation_transaction_base_sign_check CHECK (
  (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency <= 0)) NOT VALID;

-- tables/invoice_transaction.sql
ALTER TABLE public.invoice_transaction DROP CONSTRAINT invoice_transaction_base_sign_check;
ALTER TABLE public.invoice_transaction ADD CONSTRAINT invoice_transaction_base_sign_check CHECK (
  (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency <= 0)) NOT VALID;

-- tables/expenditure.sql
ALTER TABLE public.expenditure DROP CONSTRAINT expenditure_base_sign_check;
ALTER TABLE public.expenditure ADD CONSTRAINT expenditure_base_sign_check CHECK (
  (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency <= 0)) NOT VALID;

-- tables/add_take_money.sql
ALTER TABLE public.add_take_money DROP CONSTRAINT add_take_money_base_sign_check;
ALTER TABLE public.add_take_money ADD CONSTRAINT add_take_money_base_sign_check CHECK (
  (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency <= 0)) NOT VALID;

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
  IF NEW.amount <> 0 AND NEW.amount_in_base_currency = 0 THEN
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
       AND NEW.amount_in_base_currency > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      NEW.amount_in_base_currency := v_left;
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
      NEW.amount_in_base_currency := -v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    -- the cap aims at what is owed plus the change given back with this debt payment in another currency (0258)
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer)
      + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.exchange_rate <> 1 AND v_owed > 0 AND NEW.amount >= 0.01
       AND NEW.amount_in_base_currency > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      NEW.amount_in_base_currency := v_owed;
    END IF;
  ELSIF NEW.type = 'refund' AND NOT NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.refund_base', true), '') <> '' THEN
    -- REFUND CURRENCY RULE (0276): money handed back in another currency counts exactly what goes back (app.refund_base, set
    -- by fn_refund_money for this one row) when it is within one cent of it. Example: 5,000 IQD back as $3.82 at 1,310
    -- (5,004.2) counts 5,000, so the bill ends balanced.
    v_left := NULLIF(pg_catalog.current_setting('app.refund_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      NEW.amount_in_base_currency := -v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;

-- triggers/fn_invoice_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv_cur bigint; v_left numeric; v_inv_rate numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.amount <> 0 AND NEW.amount_in_base_currency = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'invoice_transaction', NULL);
  END IF;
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
    NEW.amount_in_invoice_currency := public.fn_from_base(NEW.amount_in_base_currency, v_inv_rate);
    IF NEW.amount <> 0 AND NEW.amount_in_invoice_currency = 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the invoice currency', 'invoice_transaction', NULL);
    END IF;
    -- CENT STEP RULE (0244, 0417): a payment in another currency that one cent less would not cover settles exactly what is left
    IF NEW.type = 'payment' AND v_left > 0 AND NEW.amount >= 0.01
       AND NEW.amount_in_invoice_currency > v_left
       AND public.fn_from_base(public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate), v_inv_rate) < v_left THEN
      NEW.amount_in_invoice_currency := v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_fill_base() FROM PUBLIC;

-- triggers/fn_expenditure_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_expenditure_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'expenditure', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.amount <> 0 AND NEW.amount_in_base_currency = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'expenditure', NULL);
  END IF;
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
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'add_take_money', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.amount <> 0 AND NEW.amount_in_base_currency = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'add_take_money', NULL);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_add_take_money_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_add_take_money_fill_base() FROM PUBLIC;
