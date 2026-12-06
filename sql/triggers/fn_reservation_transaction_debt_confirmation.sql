-- fn_reservation_transaction_debt_confirmation() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DEBT CONFIRMATION RULE: every new positive 'debt' row on a business customer linked to an app account adds a
--           pending question for that customer (debt_confirmation); one made from a debt request that customer confirmed
--           for this bill and amount is recorded as confirmed at once (DEBT CONFIRMED FIRST RULE, 0235). Unlike the cloud's other triggers it runs for sync
--           pushes too, so a debt made on the shop's PC (or written there by hand) is asked about like any other: the
--           cloud, which the PC cannot control, decides what the customer is asked. It writes only its own cloud-only
--           table, so the pushed rows are still saved exactly as sent (SYNC PUSH SESSION RULE).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_transaction_debt_confirmation AFTER INSERT ON reservation_transaction FOR EACH ROW WHEN a
--           positive 'debt' that is not a cancellation (always, sync pushes included)
-- TABLES:   business_customer, customer, debt_request, join_table (read), debt_confirmation (insert)
-- LOCKS:    none (UNIQUE (id_business, id_reservation_transaction): a retried push asks once)
-- ERRORS:   none. A link to an account that does not exist or was deleted asks nobody (nobody could answer), and never
--           stops a sync push.

CREATE FUNCTION public.fn_reservation_transaction_debt_confirmation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v_ok boolean;
BEGIN
  SELECT bc.id_customer INTO v_app FROM public.business_customer bc WHERE bc.id_business = NEW.id_business AND bc.id = NEW.id_business_customer;
  IF v_app IS NOT NULL AND EXISTS (SELECT 1 FROM public.customer c WHERE c.id = v_app AND NOT c.is_deleted) THEN
    -- a debt made from a request this customer confirmed on the cloud, for this bill and this amount (DEBT CONFIRMED FIRST
    -- RULE, 0235), is already answered: recorded as confirmed, nobody is asked twice. Checked here on the cloud's own
    -- table, never taken from the pushed row: a shop PC that names a request the customer never confirmed gets the
    -- question asked as before.
    v_ok := NEW.id_debt_request IS NOT NULL AND EXISTS (SELECT 1 FROM public.debt_request d JOIN public.join_table j
              ON j.id_business = d.id_business AND j.id = d.id_join_table
             WHERE d.id_business = NEW.id_business AND d.id = NEW.id_debt_request AND d.confirmed_at IS NOT NULL
               AND d.amount = NEW.amount AND j.id_customer = v_app AND j.id_reservation = NEW.id_reservation);
    INSERT INTO public.debt_confirmation (id_business, id_reservation_transaction, id_customer, status, answered_at)
    VALUES (NEW.id_business, NEW.id, v_app, CASE WHEN v_ok THEN 'confirmed' ELSE 'pending' END, CASE WHEN v_ok THEN pg_catalog.now() END)
    ON CONFLICT (id_business, id_reservation_transaction) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_confirmation() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_confirmation() FROM PUBLIC;
CREATE TRIGGER trg_reservation_transaction_debt_confirmation AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_confirmation();
