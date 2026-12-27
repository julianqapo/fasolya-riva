-- my_online_payment(p_id_business bigint, p_id bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 6: back from the provider's page (ZainCash, FastPay or Qi Card), the customer's app asks the payment-gateway cloud
--            function to confirm the try; the cloud function first asks this, with the customer's own login, so a customer
--            can only ever have their own try confirmed.
-- INPUTS:    p_id_business, p_id   the try (in the address the provider sent the customer back to)
-- OUTPUT:    {"id", "status", "provider_ref", "amount", "provider": which provider it is paid with (0299),
--             "overpaid": true when a paid try landed as an overpayment (0435)}
-- TABLES:    customer_online_payment, business_payment_gateway (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login (NO_PERMISSION); the customer's own try in that business (NOT_FOUND)
-- RECORD:    none
-- CALLED BY: cloud/functions/payment-gateway (action "confirm"), with the customer's own login
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', the customer from the login.
-- ERRORS:    NO_PERMISSION, NOT_FOUND

CREATE FUNCTION public.my_online_payment(p_id_business bigint, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v jsonb;
BEGIN
  v_me := public.fn_customer_login();
  SELECT pg_catalog.jsonb_build_object(
           'id', p.id, 'status', p.status, 'provider_ref', p.provider_ref, 'amount', p.amount, 'provider', g.provider,
           'overpaid', (p.status = 'paid' AND (
             (p.id_reservation_transaction IS NOT NULL AND EXISTS (
               SELECT 1 FROM public.reservation_transaction t
                WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction AND t.type = 'overpayment'))
             OR (p.id_reservation_transaction IS NULL AND (
               p.taken_at IS NOT NULL
               OR EXISTS (SELECT 1 FROM public.business b WHERE b.id = p.id_business AND b.sync_type = 'cloud')))
           ))) INTO v
    FROM public.customer_online_payment p
    LEFT JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
   WHERE p.id_business = p_id_business AND p.id = p_id AND p.id_customer = v_me;
  IF v IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment of yours', 'customer_online_payment', p_id);
  END IF;
  RETURN v;
END
$$;
ALTER FUNCTION public.my_online_payment(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.my_online_payment(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.my_online_payment(bigint, bigint) TO authenticated;
