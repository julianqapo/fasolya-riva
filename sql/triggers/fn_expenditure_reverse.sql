-- fn_expenditure_reverse() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A cancellation row of expenditure copies currency, rate, staff and the rest from the original and
--           the amounts × −1 (REVERSAL RULE).
-- KIND:     COMPUTE
-- ATTACHED: trg_expenditure_reverse BEFORE INSERT ON expenditure FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NOT NULL)
-- TABLES:   expenditure (read)
-- LOCKS:    none
-- ERRORS:   NOT_FOUND, ALREADY_A_REVERSAL.

CREATE FUNCTION public.fn_expenditure_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.expenditure%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.expenditure WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('row %s not found', NEW.id_reversed_transaction), 'expenditure', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'expenditure', o.id);
  END IF;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.id_staff := o.id_staff;
  NEW.id_expenditure_type := o.id_expenditure_type; NEW.id_staff_receiver := o.id_staff_receiver;
  NEW.recipient_name := o.recipient_name; NEW.payment_method := o.payment_method;
  NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_expenditure_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_expenditure_reverse() FROM PUBLIC;

CREATE TRIGGER trg_expenditure_reverse BEFORE INSERT ON public.expenditure
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_reversed_transaction IS NOT NULL)) EXECUTE FUNCTION public.fn_expenditure_reverse();
