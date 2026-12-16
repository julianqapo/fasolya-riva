-- fn_payment_gateway_not_while_paying() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  ONLINE PAYMENT GATEWAY RULE point 2 (0359), held by the table (DATABASE IS THE GATE RULE): the account a business
--           is paid into (business_payment_gateway.settings: the store, client or terminal; is_test_mode: the test or live
--           server) does not change while a customer may still be paying into it: a try of that account still pending
--           (customer_online_payment.status) and under an hour old (customer_online_payment.created_at), the time a provider's
--           page can be used (point 9). A new secret alone (the same account, its password changed) is never refused.
--           save_payment_gateway is the one way in today; this holds it for any later one.
--           Why: the payment-gateway function and the sweep ask about a try with the account as it is now, never as it was
--           when the try began, so a try paid into the old account was looked for in the new one, answered "not found",
--           and stayed pending for ever: on no bill, not in Corrections, and the bill asked for the money again. Example:
--           Sara (customer_online_payment.id 812, amount 40,000, provider_ref 'fasolya7x812') is on FastPay's page when
--           Riva saves store "riva-new" over "riva-old"; Sara pays into riva-old, and riva-new never knows order
--           fasolya7x812. Now Riva's save is refused until Sara's payment is answered, or an hour has passed.
--           Why the tries with no page too: the function reads the account before it asks the provider for the page; a
--           save between the two would give Sara a page of the old account with nothing waiting to refuse it.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_payment_gateway_not_while_paying BEFORE UPDATE OF settings, is_test_mode ON business_payment_gateway FOR EACH ROW
--           WHEN (OLD.settings IS DISTINCT FROM NEW.settings OR OLD.is_test_mode IS DISTINCT FROM NEW.is_test_mode)
-- TABLES:   customer_online_payment (read), filtered by NEW.id_business and NEW.id
-- LOCKS:    the business lock (pg_advisory_xact_lock(NEW.id_business), the one start_online_payment and start_debt_payment
--           hold while they save a try), so no try is saved between the read and the change
-- ERRORS:   PAYMENTS_IN_PROGRESS while a try of this account is pending and under an hour old

CREATE FUNCTION public.fn_payment_gateway_not_while_paying()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(NEW.id_business);
  IF EXISTS (SELECT 1 FROM public.customer_online_payment p
              WHERE p.id_business = NEW.id_business AND p.id_business_payment_gateway = NEW.id
                AND p.status = 'pending' AND p.created_at > pg_catalog.now() - interval '1 hour') THEN
    PERFORM public.fn_raise('PAYMENTS_IN_PROGRESS', 'a customer is paying online with this account right now; try again in a few minutes',
      'business_payment_gateway', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_payment_gateway_not_while_paying() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_payment_gateway_not_while_paying() FROM PUBLIC;

CREATE TRIGGER trg_payment_gateway_not_while_paying BEFORE UPDATE OF settings, is_test_mode ON public.business_payment_gateway
  FOR EACH ROW WHEN (OLD.settings IS DISTINCT FROM NEW.settings OR OLD.is_test_mode IS DISTINCT FROM NEW.is_test_mode)
  EXECUTE FUNCTION public.fn_payment_gateway_not_while_paying();
