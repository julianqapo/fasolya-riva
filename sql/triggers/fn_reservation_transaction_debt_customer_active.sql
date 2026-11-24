-- fn_reservation_transaction_debt_customer_active() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE: a new debt (a positive 'debt' row, not a cancellation) goes only on a business
--           customer who is active and not removed (CUSTOMER_INACTIVE). close_bill and correct_transaction check first.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_debt_customer_active BEFORE INSERT ON reservation_transaction FOR EACH ROW WHEN a
--           positive 'debt' that is not a cancellation (skips sync pushes)
-- TABLES:   business_customer (read)
-- LOCKS:    none (close_bill and correct_transaction lock the customer first)
-- ERRORS:   CUSTOMER_INACTIVE.

CREATE FUNCTION public.fn_reservation_transaction_debt_customer_active()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.business_customer c WHERE c.id_business = NEW.id_business AND c.id = NEW.id_business_customer
                   AND c.is_active AND NOT c.is_deleted) THEN
    PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', NEW.id_business_customer),
      'business_customer', NEW.id_business_customer);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_customer_active() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_customer_active() FROM PUBLIC;
CREATE TRIGGER trg_reservation_transaction_debt_customer_active BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_customer_active();
