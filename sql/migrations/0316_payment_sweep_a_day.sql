-- 0316_payment_sweep_a_day.sql
--
-- RUNS ON:  cloud
-- WHAT:     list_waiting_online_payments asks a try for 24 hours instead of 60 minutes: every minute in its first hour, then
--           every 10 minutes of its own age; each try says whether a "failed" answer is final yet ("final": over an hour old),
--           so the payment sweep records "failed" only then (cloud/functions/payment-sweep/sweep.ts).
-- WHY:      a provider that could not answer within the hour left a paid try pending for ever, on no bill and no screen.
--           Example: Sara pays 40,000 IQD with Qi Card at 21:00 and loses signal; Qi Card's status service is down until
--           22:10; the money is in Riva's account, and the cashier takes 40,000 cash from her friend too.
-- SAFE:     a read only; the output gains one key, which the sweep of before 0316 ignores (it records only "paid").
-- MATCHES:  sql/rpc/list_waiting_online_payments.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 9.

CREATE OR REPLACE FUNCTION public.list_waiting_online_payments()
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
