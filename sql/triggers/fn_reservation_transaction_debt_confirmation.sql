-- fn_reservation_transaction_debt_confirmation() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DEBT CONFIRMATION RULE: every new positive 'debt' row on a business customer linked to an app account adds a
--           pending question for that customer (debt_confirmation). Unlike the cloud's other triggers it runs for sync
--           pushes too, so a debt made on the shop's PC (or written there by hand) is asked about like any other: the
--           cloud, which the PC cannot control, decides what the customer is asked. It writes only its own cloud-only
--           table, so the pushed rows are still saved exactly as sent (SYNC PUSH SESSION RULE).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_transaction_debt_confirmation AFTER INSERT ON reservation_transaction FOR EACH ROW WHEN a
--           positive 'debt' that is not a cancellation (always, sync pushes included)
-- TABLES:   business_customer, customer (read), debt_confirmation (insert)
-- LOCKS:    none (UNIQUE (id_business, id_reservation_transaction): a retried push asks once)
-- ERRORS:   none. A link to an account that does not exist or was deleted asks nobody (nobody could answer), and never
--           stops a sync push.

CREATE FUNCTION public.fn_reservation_transaction_debt_confirmation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid;
BEGIN
  SELECT bc.id_customer INTO v_app FROM public.business_customer bc WHERE bc.id_business = NEW.id_business AND bc.id = NEW.id_business_customer;
  IF v_app IS NOT NULL AND EXISTS (SELECT 1 FROM public.customer c WHERE c.id = v_app AND NOT c.is_deleted) THEN
    INSERT INTO public.debt_confirmation (id_business, id_reservation_transaction, id_customer)
    VALUES (NEW.id_business, NEW.id, v_app) ON CONFLICT (id_business, id_reservation_transaction) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_confirmation() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_confirmation() FROM PUBLIC;
CREATE TRIGGER trg_reservation_transaction_debt_confirmation AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_confirmation();
