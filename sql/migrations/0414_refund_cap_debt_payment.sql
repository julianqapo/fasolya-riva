-- 0414_refund_cap_debt_payment
--
-- RUNS ON: both
-- WHAT:    Changes trg_reservation_transaction_refund_cap from a BEFORE INSERT trigger on new refunds only into a deferred
--          AFTER INSERT constraint trigger covering every negative payment, refund or debt_payment row (including
--          cancellations and corrections). Preserves the WRONG RATE CORRECTION RULE (0274) exception for a revalued
--          payment's change copy by checking the actual rows rather than a session setting.
-- WHY:     fn_money_back counts debt_payment rows as real money that came in on the bill, so a refund can pay that money
--          back. Because trg_reservation_transaction_refund_cap only ran on new refund rows, cancelling or lowering a
--          debt_payment (or lowering a payment) after a refund succeeded and left the bill with more money refunded than
--          ever came in. Example: 100 on debt, +30 debt_payment, -30 cash refund (0 paid left), then cancelling the +30
--          debt_payment left 0 paid and 30 refunded (-30 net).
-- SAFE:    Replaces the trigger function and recreates the trigger on reservation_transaction; no table columns or saved
--          rows change, and sync pushes still bypass the trigger.
-- MATCHES: sql/triggers/fn_reservation_transaction_refund_cap.sql; sql/tables/reservation_transaction.sql;
--          sql/rpc/cancel_transaction.sql; sql/rpc/correct_transaction.sql; sql/RULES.md MONEY BACK,
--          WRONG RATE CORRECTION RULE

-- triggers/fn_reservation_transaction_refund_cap.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_refund_cap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_in numeric; v_in_no_change numeric;
BEGIN
  SELECT COALESCE(SUM(amount_in_base_currency), 0),
         COALESCE(SUM(amount_in_base_currency) FILTER (WHERE NOT is_change), 0)
    INTO v_in, v_in_no_change
    FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
     AND type IN ('payment', 'refund', 'debt_payment');
  IF v_in < 0 THEN
    -- WRONG RATE CORRECTION RULE (0274): a payment saved at a mistyped rate whose change was already handed out may end
    -- below 0 when revalued at today's rate (correct_transaction writes off the gap). Checked from the rows themselves so
    -- no caller can bypass the cap by setting app.correction_todays_rate: non-change money in is still >= 0, and this row
    -- is either the revalued change copy or the reversal of the same-currency payment that was revalued with change.
    -- Example: $2 cash at 13,100 gave 11,200 IQD back; at 1,310 only 2,620 came in, and 8,580 of cash given out is written off.
    IF v_in_no_change >= 0 AND (
      (NEW.is_change AND NEW.id_corrected_transaction IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.reservation_transaction n
          JOIN public.reservation_transaction o ON o.id_business = n.id_business AND o.id = n.id_corrected_transaction
          JOIN public.reservation_transaction co ON co.id_business = NEW.id_business AND co.id = NEW.id_corrected_transaction
         WHERE n.id_business = NEW.id_business AND n.id = NEW.id_payment_transaction
           AND n.id_currency = o.id_currency
           AND (n.exchange_rate <> o.exchange_rate OR NEW.exchange_rate <> co.exchange_rate)))
      OR (NEW.id_reversed_transaction IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.reservation_transaction n
         WHERE n.id_business = NEW.id_business AND n.id_corrected_transaction = NEW.id_reversed_transaction
           AND n.id_currency = NEW.id_currency
           AND EXISTS (SELECT 1 FROM public.reservation_transaction c
                         JOIN public.reservation_transaction co ON co.id_business = c.id_business AND co.id = c.id_corrected_transaction
                        WHERE c.id_business = n.id_business AND c.id_payment_transaction = n.id
                          AND c.is_change AND c.id_corrected_transaction IS NOT NULL
                          AND (n.exchange_rate <> NEW.exchange_rate OR c.exchange_rate <> co.exchange_rate))))
    ) THEN
      RETURN NULL;
    END IF;
    PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: net money on this bill would be %s (below 0)',
      NEW.id_reservation, v_in), 'reservation', NEW.id_reservation);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_refund_cap() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_refund_cap() FROM PUBLIC;

DROP TRIGGER trg_reservation_transaction_refund_cap ON public.reservation_transaction;
CREATE CONSTRAINT TRIGGER trg_reservation_transaction_refund_cap AFTER INSERT ON public.reservation_transaction
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
  WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.type IN ('payment', 'refund', 'debt_payment') AND NEW.amount_in_base_currency < 0)
  EXECUTE FUNCTION public.fn_reservation_transaction_refund_cap();
