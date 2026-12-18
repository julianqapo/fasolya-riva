-- fn_online_payment_account() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  ONLINE PAYMENT GATEWAY RULE point 2 (owner, 2026-12-18, 0370), held by the table (DATABASE IS THE GATE RULE): each
--           online payment try keeps the account it is paid into, copied from the business's account when the try is saved
--           (business_payment_gateway.settings, secret_id, is_test_mode → customer_online_payment.gateway_settings,
--           gateway_secret_id, gateway_is_test_mode), and that copy never changes. The payment-gateway function starts the
--           payment with it and the customer's way back and the payment sweep ask about it with it, whatever the owner
--           saves later.
--           Why: the business keeps one account per provider, and saving another one replaced it; a try was asked about with
--           the account as it is now, so a try paid into the old one was looked for in the new one, answered "not found", and
--           never reached the bill. Example: Sara pays 30,000 with FastPay at 20:25 into store "riva-old"; at 21:40 Riva saves
--           store "riva-new"; her try is still asked at riva-old, and table 4's bill shows it paid.
--           (Replaced 0370: trg_payment_gateway_not_while_paying, 0359, refused another account for an hour after a try
--           began, while a try is asked about for 24 hours.)
--           On insert the copy is always taken from the account, whatever the insert says, so no function can start a try
--           with an account of its choosing.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD (it also fills the copy on insert)
-- ATTACHED: trg_online_payment_account BEFORE INSERT OR UPDATE OF gateway_settings, gateway_secret_id, gateway_is_test_mode ON
--           customer_online_payment FOR EACH ROW
-- TABLES:   business_payment_gateway (read), filtered by NEW.id_business and NEW.id_business_payment_gateway
-- LOCKS:    none of its own: the account row is read as it is (one row, one read: the old account or the new one, never half);
--           start_online_payment and start_debt_payment hold the business lock that save_payment_gateway also takes
-- ERRORS:   INVALID_VALUE when the copy of a saved try would change

CREATE FUNCTION public.fn_online_payment_account()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT g.settings, g.secret_id, g.is_test_mode INTO NEW.gateway_settings, NEW.gateway_secret_id, NEW.gateway_is_test_mode
      FROM public.business_payment_gateway g WHERE g.id_business = NEW.id_business AND g.id = NEW.id_business_payment_gateway;
  ELSIF (NEW.gateway_settings, NEW.gateway_secret_id, NEW.gateway_is_test_mode)
        IS DISTINCT FROM (OLD.gateway_settings, OLD.gateway_secret_id, OLD.gateway_is_test_mode) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the account an online payment is paid into never changes', 'customer_online_payment', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_account() FROM PUBLIC;

CREATE TRIGGER trg_online_payment_account BEFORE INSERT OR UPDATE OF gateway_settings, gateway_secret_id, gateway_is_test_mode
  ON public.customer_online_payment FOR EACH ROW EXECUTE FUNCTION public.fn_online_payment_account();
