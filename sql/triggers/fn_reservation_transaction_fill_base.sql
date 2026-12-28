-- fn_reservation_transaction_fill_base() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Sets a bill money row's rate (today's, fn_current_rate) and base amount, with the rounding caps
--           for the payment that settles a bill (what is left, plus the change given back with it in another
--           currency: app.payment_change_base, set by fn_take_payment, 0229; less what stays for a debt, a write-off or
--           another payer when the money pays for one part of the bill, 0264) and the debt payment that settles a
--           bill's debt, plus the change given back with it in another currency (0258) (CENT STEP RULE, 0244: capped when one cent less, 0.01 of the paying
--           currency, would not cover it). A correction copy with the same currency and amount keeps its original's rate and base, so the
--           bill's paid ends exactly where it was; with the same currency and another amount it keeps the original's rate
--           (CORRECTION RATE RULE, 0271); only another currency takes today's, or a correction that asks for today's rate
--           (app.correction_todays_rate, set by correct_transaction: WRONG RATE CORRECTION RULE, 0274). Money handed back in
--           another currency counts exactly what goes back when within one cent of it (app.refund_base, set by
--           fn_refund_money: REFUND CURRENCY RULE, 0276), and so does change given back in another currency (app.change_base,
--           set by fn_take_payment and record_debt_payment: CHANGE CURRENCY RULE, 0277, 0278). A cancellation row is filled by its reverse trigger.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_transaction_fill_base BEFORE INSERT ON reservation_transaction FOR EACH ROW
--           WHEN (NEW.id_reversed_transaction IS NULL)
-- TABLES:   business (lock), exchange_rate, reservation, business_customer, reservation_transaction (read)
-- LOCKS:    the business row FOR KEY SHARE; the rate FOR SHARE; for a payment the bill FOR UPDATE; for a debt
--           payment the bill, then the customer FOR UPDATE
-- ERRORS:   NOT_FOUND, RATE_MISSING, INVALID_VALUE (amount converts to 0 in base currency, 0421), NUMBER_TOO_BIG (an amount above 10^15, NUMBER LIMIT RULE, 0144).

CREATE FUNCTION public.fn_reservation_transaction_fill_base()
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
    -- 0417/0436: never in the base currency (rate = 1), never when nothing is left on the bill itself (v_raw_left <= 0)
    -- or target v_left <= 0, never when amount < 0.01.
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
    -- already returned above with their original base. Example: 20,000 IQD on a 15,000 bill, $3.82 back at 1,310
    -- (5,004.2) counts 5,000, so the bill is paid exactly 15,000. Before the debt payment branch, which a debt payment's
    -- change row would enter first.
    v_left := NULLIF(pg_catalog.current_setting('app.change_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      v_base := -v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    -- the cap aims at what is owed plus the change given back with this debt payment in another currency (0258),
    -- only when open debt is actually > 0 (0436)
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

CREATE TRIGGER trg_reservation_transaction_fill_base BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_transaction IS NULL)) EXECUTE FUNCTION public.fn_reservation_transaction_fill_base();
