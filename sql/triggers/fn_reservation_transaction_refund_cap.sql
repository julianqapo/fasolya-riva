-- fn_reservation_transaction_refund_cap() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  MONEY BACK in the table (DATABASE IS THE GATE RULE, 0253): a refund never gives back more money than really came
--           in on its bill: its payments and refunds (change included) and what was paid back of its debts, all in the base
--           currency. fn_money_back checks first (REFUND_MORE_THAN_PAID). Why: what is on a tab or was forgiven never came
--           in, so it can never leave the drawer. Example: table 5 paid 10,000 cash and put 90,000 on tabs; a 50,000 refund
--           paid all in cash would hand out 40,000 nobody ever paid. Cancellations of a refund are not checked (they only
--           bring money back in).
--           A change copy saved by a correction at today's rate is not checked (WRONG RATE CORRECTION RULE, 0274): it is
--           cash already handed out at the mistyped rate.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_refund_cap BEFORE INSERT ON reservation_transaction FOR EACH ROW WHEN a 'refund' row
--           below 0 that is not a cancellation (its name sorts after _fill_base, so its base value is known; skips sync pushes:
--           a shop on the old version must not stop its sync)
-- TABLES:   reservation_transaction (read: the bill's money rows, same business)
-- LOCKS:    none (every writer of a bill's money rows holds the bill FOR UPDATE)
-- ERRORS:   REFUND_MORE_THAN_PAID.

CREATE FUNCTION public.fn_reservation_transaction_refund_cap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_in numeric;
BEGIN
  -- WRONG RATE CORRECTION RULE (0274): a change copy saved by a correction at today's rate is cash already handed out at the
  -- mistyped rate, no money leaving now; correct_transaction writes off the gap. Only a change copy (is_change,
  -- id_corrected_transaction), which only correct_transaction saves, and it sets app.correction_todays_rate on every call.
  -- Example: $2 cash at 13,100 gave 11,200 IQD back; at 1,310 only 2,620 came in, and the cap refused the correction.
  IF NEW.is_change AND NEW.id_corrected_transaction IS NOT NULL
     AND COALESCE(pg_catalog.current_setting('app.correction_todays_rate', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  SELECT COALESCE(SUM(amount_in_base_currency), 0) INTO v_in FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation AND type IN ('payment', 'refund', 'debt_payment');
  IF v_in + NEW.amount_in_base_currency < 0 THEN
    PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: %s would go back as money, only %s came in',
      NEW.id_reservation, -NEW.amount_in_base_currency, GREATEST(v_in, 0)), 'reservation', NEW.id_reservation);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_refund_cap() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_refund_cap() FROM PUBLIC;
CREATE TRIGGER trg_reservation_transaction_refund_cap BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.type = 'refund' AND NEW.amount < 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_refund_cap();
