-- fn_reservation_transaction_debt_join_local() RETURNS trigger
--
-- RUNS ON:  local only
-- PURPOSE:  DEBT CONFIRMED FIRST RULE (hybrid, 0235; replaced the DEBT FROM JOIN RULE's check of who joined): the shop PC's
--           half of fn_reservation_transaction_debt_join, the same checks. Debt requests are known only on the cloud, so
--           fn_debt_request_read reads the answer the shop PC program got from the cloud (read_bill_debts, set in
--           app.bill_debts for this one transaction). No answer for this bill, no debt. Why here and not in the program:
--           every function that saves a debt is covered, a future one too (DATABASE IS THE GATE RULE); a tablet cannot set
--           app.bill_debts, no function it may call does.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_debt_join BEFORE INSERT ON reservation_transaction FOR EACH ROW WHEN a positive 'debt'
-- TABLES:   business_customer, currency (read)
-- LOCKS:    none (the bill and the customer are already locked by the caller)
-- ERRORS:   DEBT_NEEDS_INTERNET (the bill in its id: the program then asks the cloud and runs the call once more; the tablet
--           sees it only when the cloud cannot be reached), DEBT_NEEDS_CONFIRMATION, NOT_FOUND, DEBT_NOT_CONFIRMED,
--           DEBT_AMOUNT_CHANGED, INVALID_VALUE.

CREATE FUNCTION public.fn_reservation_transaction_debt_join_local()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v jsonb;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NULL THEN
    IF NEW.id_debt_request IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt goes only on the account of the customer who confirmed it', 'debt_request', NEW.id_debt_request);
    END IF;
    RETURN NEW;
  END IF;
  -- a customer with the app owes only what they confirmed (DEBT CONFIRMED FIRST RULE, 0235)
  IF NEW.id_debt_request IS NULL THEN
    PERFORM public.fn_raise('DEBT_NEEDS_CONFIRMATION', 'this customer has the app: they confirm the debt first', 'business_customer', NEW.id_business_customer);
  END IF;
  v := public.fn_debt_request_read(NEW.id_business, NEW.id_reservation, NEW.id_debt_request);
  IF v IS NULL OR (v ->> 'id_customer')::uuid IS DISTINCT FROM v_app THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such debt request for this customer on this bill', 'debt_request', NEW.id_debt_request);
  END IF;
  IF v ->> 'status' IS DISTINCT FROM 'confirmed' THEN
    PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'the customer has not confirmed this debt', 'debt_request', NEW.id_debt_request);
  END IF;
  IF (v ->> 'amount')::numeric IS DISTINCT FROM NEW.amount
     OR NOT EXISTS (SELECT 1 FROM public.currency WHERE id_business = NEW.id_business AND id = NEW.id_currency AND is_base) THEN
    PERFORM public.fn_raise('DEBT_AMOUNT_CHANGED', 'the customer confirmed another amount', 'debt_request', NEW.id_debt_request);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join_local() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join_local() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_debt_join BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_join_local();
