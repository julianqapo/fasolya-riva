-- fn_reservation_transaction_debt_join() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DEBT FROM JOIN RULE (cloud mode): a new debt on a business customer linked to an app account is allowed only
--           if that app customer joined this bill by its QR code. A normal trigger: it does not run for sync pushes
--           (in hybrid the local server checks before closing).
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_debt_join BEFORE INSERT ON reservation_transaction FOR EACH ROW WHEN a positive 'debt'
-- TABLES:   business_customer, join_table (read)
-- LOCKS:    none (the bill and the customer are already locked by the caller)
-- ERRORS:   DEBT_NEEDS_JOIN.

CREATE FUNCTION public.fn_reservation_transaction_debt_join()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.join_table WHERE id_business = NEW.id_business
       AND id_reservation = NEW.id_reservation AND id_customer = v_app) THEN
    PERFORM public.fn_raise('DEBT_NEEDS_JOIN', 'this app customer did not join this bill', 'business_customer', NEW.id_business_customer);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_debt_join BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
 ) EXECUTE FUNCTION public.fn_reservation_transaction_debt_join();
