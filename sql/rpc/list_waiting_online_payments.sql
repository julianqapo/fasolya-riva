-- list_waiting_online_payments() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 9 (0302, 0316, 0360): the customers' online payments the payment sweep asks the
--            provider about in this run, and marks them asked (customer_online_payment.asked_at): tries still pending that the
--            provider started (provider_ref) and that are due (fn_online_payment_due: 1 minute to 24 hours old; every run in
--            their first hour, every 10 minutes after it), at most 100, the ones never asked first, then the ones asked longest
--            ago, newest first among equals.
--            Why: a try was asked about only when the customer's phone came back from the provider's page; a phone that never
--            came back (signal lost, tab closed) left a paid try pending, and after 15 minutes the bill asked for the money
--            again. Example: Sara pays 40,000 IQD with Qi Card at table 4 and loses signal on Qi Card's page; a minute or two
--            later the sweep hears "paid" and table 4's bill shows it, before the cashier takes 40,000 from her friend.
--            Why from 1 minute: a customer who comes back is asked about at once on their own way back.
--            Why up to 24 hours (0316; replaced: 60 minutes): a provider that cannot answer for an hour left a paid try pending
--            for ever. Example: Sara pays at 21:00, Qi Card's status service is down until 22:10, and the money sat in Riva's
--            account on no bill and no screen. Why every 10 minutes after the first hour: an abandoned try asked every minute
--            for a day is 1,440 calls.
--            Why the one asked longest ago first, and marked asked here (0360; replaced: the 100 newest, each time): abandoned
--            pages stay pending at the provider for the whole day, so with over 100 newer tries waiting the older ones were
--            never asked. Example: on a busy Friday Sara's 40,000, paid at 21:00 with her signal lost, was left out of every run
--            and stayed pending on no bill. Marked as they are listed, before the provider is asked, so a try whose account
--            gives no answer moves to the back too and never keeps the others out, and two runs never ask about one try at
--            once. A try the run never reached (its 25 seconds ran out) is given back by the sweep, never asked
--            (release_waiting_online_payments, 0369), so it is first the next run. Why: before, it stayed marked, and the oldest
--            ones, at the end of the list again, were never really asked; Sara's 30,000 paid at 20:50 was heard at 23:30.
--            A failed try is final (owner, 2026-12-15): the customer's next tap is a new try; recording "failed" takes the
--            abandoned tries off this list.
-- INPUTS:    none
-- OUTPUT:    [{"id_business", "id", "provider", "provider_ref"}], [] when nothing is due
-- TABLES:    customer_online_payment (update: asked_at; read), business_payment_gateway (read)
-- LOCKS:     the tries it lists, FOR UPDATE SKIP LOCKED: a try being finished (finish_online_payment holds it) is left for the
--            next run, and the list never waits
-- CHECKS:    none (no input)
-- CALLED BY: cloud/functions/payment-sweep, as the role fasolya_payments (wake_payment_sweep checks fn_online_payment_due itself:
--            this list marks what it lists; the sweep gives back what it did not reach, release_waiting_online_payments)
-- ACCESS:    granted only to fasolya_payments, never to logins (it lists every business's tries). SECURITY DEFINER,
--            SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.list_waiting_online_payments()
RETURNS jsonb
LANGUAGE sql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH due AS (
    SELECT p.id_business, p.id, p.id_business_payment_gateway, p.provider_ref, p.asked_at, p.created_at
      FROM public.customer_online_payment p
     WHERE p.status = 'pending' AND p.provider_ref IS NOT NULL AND public.fn_online_payment_due(p.created_at, p.asked_at)
     ORDER BY p.asked_at ASC NULLS FIRST, p.created_at DESC
     LIMIT 100
       FOR UPDATE SKIP LOCKED
  ), asked AS (
    UPDATE public.customer_online_payment p SET asked_at = pg_catalog.now()
      FROM due WHERE p.id_business = due.id_business AND p.id = due.id
    RETURNING p.id
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', d.id_business, 'id', d.id,
           'provider', g.provider, 'provider_ref', d.provider_ref)
           ORDER BY d.asked_at ASC NULLS FIRST, d.created_at DESC), '[]'::jsonb)
    FROM due d
    JOIN asked a ON a.id = d.id
    JOIN public.business_payment_gateway g ON g.id_business = d.id_business AND g.id = d.id_business_payment_gateway
$$;
ALTER FUNCTION public.list_waiting_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_waiting_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_waiting_online_payments() TO fasolya_payments;
