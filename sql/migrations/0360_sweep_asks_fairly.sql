-- 0360_sweep_asks_fairly
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 9: the payment sweep asks every waiting try in turn.
--          customer_online_payment.asked_at (new) says when the sweep last asked the provider about a try;
--          list_waiting_online_payments lists at most 100 due tries, the ones never asked first, then the ones asked longest
--          ago, and marks them asked as it lists them; a try is due (fn_online_payment_due, new) 1 minute to 24 hours old, every
--          run in its first hour, every 10 minutes after it, counted from its last ask (replaced: its age in whole minutes
--          ending in 0). wake_payment_sweep checks fn_online_payment_due itself, so its look marks nothing. The list no longer
--          says "final": a failed try is final (owner, 2026-12-15), so the sweep records "failed" as soon as the provider says it
--          (cloud/functions/payment-sweep/sweep.ts).
-- WHY:     the list was the 100 newest tries each run, and abandoned pages stay pending at the provider all day, so on a busy
--          night an older paid try was never asked and stayed pending on no bill. Example: Sara pays 40,000 IQD with Qi Card at
--          21:00 (customer_online_payment.id 812) and loses signal; 120 restaurants keep more than 100 newer tries waiting, 812
--          leaves the list at 21:00 the next day, and table 4 paid the 40,000 again in cash.
-- SAFE:    one new empty column (no saved row changes), one new internal function, one replaced function with the same inputs
--          (none) and one key less in its answer (only the payment sweep reads it, uploaded in the same release), one replaced
--          procedure. Cloud only: the table is cloud only.
-- MATCHES: sql/tables/customer_online_payment.sql; sql/rpc/fn_online_payment_due.sql; sql/rpc/list_waiting_online_payments.sql;
--          sql/rpc/wake_payment_sweep.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 9
-- TESTS:   sql_test/attack/96_payment_sweep.sql

ALTER TABLE public.customer_online_payment ADD COLUMN asked_at timestamptz NULL;

-- rpc/fn_online_payment_due.sql
CREATE FUNCTION public.fn_online_payment_due(p_created_at timestamptz, p_asked_at timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT p_created_at <= pg_catalog.now() - interval '1 minute' AND p_created_at > pg_catalog.now() - interval '24 hours'
     AND (p_asked_at IS NULL
          OR p_asked_at <= pg_catalog.now() - CASE WHEN p_created_at > pg_catalog.now() - interval '60 minutes'
                                                   THEN interval '30 seconds' ELSE interval '9 minutes 30 seconds' END)
$$;
ALTER FUNCTION public.fn_online_payment_due(timestamptz, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_due(timestamptz, timestamptz) FROM PUBLIC;

-- rpc/list_waiting_online_payments.sql
CREATE OR REPLACE FUNCTION public.list_waiting_online_payments()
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

-- rpc/wake_payment_sweep.sql
CREATE OR REPLACE PROCEDURE public.wake_payment_sweep()
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_url text; v_key text;
BEGIN
  -- a try with no page after its minute never gets one: it ends here, since no provider answer can come for it (0345)
  UPDATE public.customer_online_payment SET status = 'failed', failure_reason = 'no payment page within a minute', updated_at = pg_catalog.now()
   WHERE status = 'pending' AND provider_ref IS NULL AND NOT public.fn_online_payment_holds(NULL, created_at);
  -- the same tries the sweep's list takes, without marking them asked (0360)
  IF NOT EXISTS (SELECT 1 FROM public.customer_online_payment
                  WHERE status = 'pending' AND provider_ref IS NOT NULL AND public.fn_online_payment_due(created_at, asked_at)) THEN
    RETURN;
  END IF;
  IF pg_catalog.to_regproc('net.http_post') IS NULL OR pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_url USING 'payment_sweep_url';
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_key USING 'payment_sweep_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_url, '{}'::jsonb, pg_catalog.jsonb_build_object('Content-Type', 'application/json', 'x-sweep-key', v_key);
END
$$;
ALTER PROCEDURE public.wake_payment_sweep() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.wake_payment_sweep() FROM PUBLIC;
