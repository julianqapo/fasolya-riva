-- fn_business_customer_debt() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Keeps business_customer.debt (DEBT RULE): + a 'debt' row, − a 'debt_payment' or
--           'debt_write_off' row; a cancellation row undoes its original by its opposite sign.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_transaction_customer_debt AFTER INSERT ON reservation_transaction FOR EACH ROW
--           WHEN (NEW.type IN ('debt', 'debt_payment', 'debt_write_off'))
-- TABLES:   business_customer (update)
-- LOCKS:    the customer row, by the one-statement UPDATE
-- ERRORS:   none (CHECK debt >= 0 refuses a customer owing less than nothing).

CREATE FUNCTION public.fn_business_customer_debt()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.business_customer
     SET debt = debt + CASE NEW.type WHEN 'debt' THEN NEW.amount_in_base_currency ELSE -NEW.amount_in_base_currency END
   WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_customer_debt() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_customer_debt() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_customer_debt AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.type IN ('debt', 'debt_payment', 'debt_write_off'))) EXECUTE FUNCTION public.fn_business_customer_debt();
