-- fn_reservation_transaction_change_cash() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  CHANGE GIVEN BACK RULE in the table (DATABASE IS THE GATE RULE, 0096): a new change row (is_change, not a
--           cancellation) is saved only when the payment it belongs to was paid in cash. fn_take_payment checks first
--           (CHANGE_NEEDS_CASH). Why: change is cash leaving the drawer; for a card payment nothing came into the
--           drawer. Example: "$100 by card" with 116,000 IQD change closed a 15,000 bill and the waiter kept 116,000
--           cash. A cancellation of a change row saved before 0096 is not refused, so old bills can still be corrected.
--           The change is also worth less than the money handed over with that payment, both turned into the base
--           currency at the owner's rates (0230; fn_take_payment checks first, INVALID_VALUE). Why: between two
--           currencies nothing limited the change. Example: "$1 cash, 100,000 IQD change" on a bill paid by a card never
--           swiped; the drawer count still matched and the cashier kept 100,000 IQD.
--           A bill payment's change is a 'refund' row; a debt payment's change (0258) is a 'debt_payment' row of the same
--           customer and the same bill. Why: the change of Ahmed's debt payment must never land on another customer's
--           debt or a bill it was not paid on.
--           A change copy saved by a correction at today's rate is not checked for its worth (WRONG RATE CORRECTION RULE,
--           0274): it is cash already handed out at the mistyped rate, and the correction writes off the gap.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_change_cash BEFORE INSERT ON reservation_transaction FOR EACH ROW WHEN a change
--           row that is not a cancellation (skips sync pushes: a shop on the old version must not stop its sync)
-- TABLES:   reservation_transaction (read: the linked payment, same business); exchange_rate (read)
-- LOCKS:    none (the payment row is append-only, and the calling function holds the bill FOR UPDATE)
-- ERRORS:   CHANGE_NEEDS_CASH, INVALID_VALUE (change in the same currency as its payment, or worth as much as the payment or more).

CREATE FUNCTION public.fn_reservation_transaction_change_cash()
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
  -- Example: the dollar typed 13,100; $2 cash on a 15,000 bill gave 11,200 IQD back; at 1,310 the $2 is 2,620, and the
  -- check refused the correction although the 11,200 really left the drawer.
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
CREATE TRIGGER trg_reservation_transaction_change_cash BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.is_change AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_change_cash();
