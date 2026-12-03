-- fn_reservation_transaction_debt_join_local() RETURNS trigger
--
-- RUNS ON:  local only
-- PURPOSE:  DEBT FROM JOIN RULE (hybrid): the shop PC's half of fn_reservation_transaction_debt_join. A new debt on a business
--           customer linked to an app account is allowed only if that app customer joined this bill by its QR code. Who joined
--           (join_table) is known only on the cloud, so the shop PC program asks it (read_bill_joins) and sets the answer in
--           app.bill_joins for this one transaction: {"id_reservation": 412, "customers": ["<id>", …]}. No answer for this bill,
--           no debt. Why here and not in the program: every function that saves a debt is covered, a future one too
--           (DATABASE IS THE GATE RULE); a tablet cannot set app.bill_joins, no function it may call does.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_debt_join BEFORE INSERT ON reservation_transaction FOR EACH ROW WHEN a positive 'debt'
-- TABLES:   business_customer (read)
-- LOCKS:    none (the bill and the customer are already locked by the caller; a join, once made, is never removed from the list)
-- ERRORS:   DEBT_NEEDS_INTERNET (the bill in its id: the program then asks the cloud and runs the call once more; the tablet
--           sees it only when the cloud cannot be reached), DEBT_NEEDS_JOIN.

CREATE FUNCTION public.fn_reservation_transaction_debt_join_local()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v_joins jsonb;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NULL THEN RETURN NEW; END IF;
  v_joins := NULLIF(pg_catalog.current_setting('app.bill_joins', true), '')::jsonb;
  -- nobody asked the cloud about this bill in this transaction: never saved on a guess
  IF v_joins IS NULL OR (v_joins ->> 'id_reservation')::bigint IS DISTINCT FROM NEW.id_reservation THEN
    PERFORM public.fn_raise('DEBT_NEEDS_INTERNET', 'who joined this bill is known only on the cloud', 'reservation', NEW.id_reservation);
  END IF;
  IF NOT COALESCE((v_joins -> 'customers') ? v_app::text, false) THEN
    PERFORM public.fn_raise('DEBT_NEEDS_JOIN', 'this app customer did not join this bill', 'business_customer', NEW.id_business_customer);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join_local() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join_local() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_debt_join BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_join_local();
