-- fn_reservation_transaction_reverse() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A cancellation row of a bill money row copies everything from the original (type, bill,
--           customer, currency, rate, method, change link, staff) and both amounts × −1 (REVERSAL RULE).
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_transaction_reverse BEFORE INSERT ON reservation_transaction FOR EACH ROW
--           WHEN (NEW.id_reversed_transaction IS NOT NULL)
-- TABLES:   reservation_transaction (read)
-- LOCKS:    none (cancel_transaction locks the bill first)
-- ERRORS:   NOT_FOUND, ALREADY_A_REVERSAL, CHANGE_LINKED (a change row cancelled before its payment).

CREATE FUNCTION public.fn_reservation_transaction_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('payment %s not found', NEW.id_reversed_transaction), 'reservation_transaction', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'reservation_transaction', o.id);
  END IF;
  -- CHANGE GIVEN BACK RULE in the table (DATABASE IS THE GATE RULE): change is cancelled only after its payment
  IF o.is_change AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = NEW.id_business
                                   AND x.id_reversed_transaction = o.id_payment_transaction) THEN
    PERFORM public.fn_raise('CHANGE_LINKED', pg_catalog.format('change %s is cancelled only with its payment', o.id), 'reservation_transaction', o.id);
  END IF;
  NEW.type := o.type; NEW.id_reservation := o.id_reservation; NEW.id_business_customer := o.id_business_customer;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.payment_method := o.payment_method;
  NEW.is_change := o.is_change; NEW.id_payment_transaction := o.id_payment_transaction; NEW.id_staff := o.id_staff;
  NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_reverse() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_reverse BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_transaction IS NOT NULL)) EXECUTE FUNCTION public.fn_reservation_transaction_reverse();
