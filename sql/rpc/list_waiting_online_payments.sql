-- list_waiting_online_payments() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 9 (0302): the customers' online payments the payment sweep asks the provider
--            about: tries still pending that the provider started (provider_ref), begun 1 to 60 minutes ago, newest first,
--            at most 100. Why: a try was asked about only when the customer's phone came back from the provider's page; a
--            phone that never came back (signal lost, tab closed) left a paid try pending, and after 15 minutes the bill
--            asked for the money again. Example: Sara pays 40,000 IQD with Qi Card at table 4 and loses signal on Qi Card's
--            page; a minute or two later the sweep hears "paid" and table 4's bill shows it, before the cashier takes 40,000
--            from her friend.
--            Why from 1 minute: a customer who comes back is asked about at once on their own way back. Why up to 60 minutes:
--            paying on a provider's page takes minutes, and an abandoned try is never paid, so asking it for ever would only
--            cost calls. Why newest first: a try under 15 minutes old still holds the bill (start_online_payment), so its
--            answer matters most when a run cannot ask them all.
--            wake_payment_sweep calls it too, to wake the sweep only when something waits: the window is written once, here.
-- INPUTS:    none
-- OUTPUT:    [{"id_business", "id", "provider", "provider_ref"}], [] when nothing waits
-- TABLES:    customer_online_payment, business_payment_gateway (read)
-- LOCKS:     none: a read; finish_online_payment locks the try when it records the answer
-- CHECKS:    none (no input)
-- CALLED BY: cloud/functions/payment-sweep, as the role fasolya_payments; wake_payment_sweep (the database owner)
-- ACCESS:    granted only to fasolya_payments, never to logins (it lists every business's tries). SECURITY DEFINER,
--            SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.list_waiting_online_payments()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', w.id_business, 'id', w.id,
           'provider', w.provider, 'provider_ref', w.provider_ref) ORDER BY w.created_at DESC), '[]'::jsonb)
    FROM (SELECT p.id_business, p.id, g.provider, p.provider_ref, p.created_at
            FROM public.customer_online_payment p
            JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
           WHERE p.status = 'pending' AND p.provider_ref IS NOT NULL
             AND p.created_at <= pg_catalog.now() - interval '1 minute' AND p.created_at > pg_catalog.now() - interval '60 minutes'
           ORDER BY p.created_at DESC
           LIMIT 100) w
$$;
ALTER FUNCTION public.list_waiting_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_waiting_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_waiting_online_payments() TO fasolya_payments;
