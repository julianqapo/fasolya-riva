-- list_waiting_online_payments() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 9 (0302, 0316): the customers' online payments the payment sweep asks the
--            provider about: tries still pending that the provider started (provider_ref), begun 1 minute to 24 hours ago,
--            newest first, at most 100. In their first hour every run (every minute); after it only every 10 minutes of the
--            try's own age (at 60, 70, 80 … minutes old). Each says whether a "failed" answer is final yet ("final": over an hour
--            old), so the sweep records "failed" only then.
--            Why: a try was asked about only when the customer's phone came back from the provider's page; a phone that never
--            came back (signal lost, tab closed) left a paid try pending, and after 15 minutes the bill asked for the money
--            again. Example: Sara pays 40,000 IQD with Qi Card at table 4 and loses signal on Qi Card's page; a minute or two
--            later the sweep hears "paid" and table 4's bill shows it, before the cashier takes 40,000 from her friend.
--            Why from 1 minute: a customer who comes back is asked about at once on their own way back.
--            Why up to 24 hours (0316; replaced: 60 minutes): a provider that cannot answer for an hour left a paid try pending
--            for ever. Example: Sara pays at 21:00, Qi Card's status service is down until 22:10, and the money sat in Riva's
--            account on no bill and no screen. Why every 10 minutes after the first hour: an abandoned try asked every minute
--            for a day is 1,440 calls; why by the try's own age: the tries are spread over the minutes, never all at once.
--            Why "failed" only after an hour: on the provider's page a failure is not final (a wrong PIN, typed again, then
--            pays); after an hour the page cannot be used, so "failed" or "expired" is final, and recording it takes the
--            abandoned tries off this list.
--            Why newest first: a try under 15 minutes old still holds the bill (start_online_payment), so its answer matters
--            most when a run cannot ask them all.
--            wake_payment_sweep calls it too, to wake the sweep only when something waits: the window is written once, here.
-- INPUTS:    none
-- OUTPUT:    [{"id_business", "id", "provider", "provider_ref", "final"}], [] when nothing waits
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
           'provider', w.provider, 'provider_ref', w.provider_ref, 'final', w.created_at <= pg_catalog.now() - interval '60 minutes')
           ORDER BY w.created_at DESC), '[]'::jsonb)
    FROM (SELECT p.id_business, p.id, g.provider, p.provider_ref, p.created_at
            FROM public.customer_online_payment p
            JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
           WHERE p.status = 'pending' AND p.provider_ref IS NOT NULL
             AND p.created_at <= pg_catalog.now() - interval '1 minute' AND p.created_at > pg_catalog.now() - interval '24 hours'
             -- the first hour every minute; then when the try's age in whole minutes ends in 0
             AND (p.created_at > pg_catalog.now() - interval '60 minutes'
                  OR pg_catalog.floor(EXTRACT(EPOCH FROM pg_catalog.now() - p.created_at) / 60)::bigint % 10 = 0)
           ORDER BY p.created_at DESC
           LIMIT 100) w
$$;
ALTER FUNCTION public.list_waiting_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_waiting_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_waiting_online_payments() TO fasolya_payments;
