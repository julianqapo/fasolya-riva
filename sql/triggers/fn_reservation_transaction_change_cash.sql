-- fn_reservation_transaction_change_cash() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  CHANGE GIVEN BACK RULE in the table (DATABASE IS THE GATE RULE, 0096): a new change row (is_change, not a
--           cancellation) is saved only when the payment it belongs to was paid in cash. fn_take_payment checks first
--           (CHANGE_NEEDS_CASH). Why: change is cash leaving the drawer; for a card payment nothing came into the
--           drawer. Example: "$100 by card" with 116,000 IQD change closed a 15,000 bill and the waiter kept 116,000
--           cash. A cancellation of a change row saved before 0096 is not refused, so old bills can still be corrected.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_change_cash BEFORE INSERT ON reservation_transaction FOR EACH ROW WHEN a change
--           row that is not a cancellation (skips sync pushes: a shop on the old version must not stop its sync)
-- TABLES:   reservation_transaction (read: the linked payment, same business)
-- LOCKS:    none (the payment row is append-only, and the calling function holds the bill FOR UPDATE)
-- ERRORS:   CHANGE_NEEDS_CASH.

CREATE FUNCTION public.fn_reservation_transaction_change_cash()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.reservation_transaction p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_payment_transaction
                   AND p.type = 'payment' AND p.payment_method = 'cash') THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', pg_catalog.format('change %s is given back only for a cash payment', NEW.id_payment_transaction),
      'reservation_transaction', NEW.id_payment_transaction);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_change_cash() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_change_cash() FROM PUBLIC;
CREATE TRIGGER trg_reservation_transaction_change_cash BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.is_change AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_change_cash();
