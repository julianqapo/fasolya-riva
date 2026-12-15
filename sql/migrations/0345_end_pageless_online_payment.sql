-- 0345_end_pageless_online_payment
--
-- RUNS ON: cloud
-- WHAT:    wake_payment_sweep (pg_cron, every minute) first ends each online payment try that never got the provider's page:
--          customer_online_payment.status 'pending', provider_ref NULL, created_at over a minute ago becomes 'failed', with
--          failure_reason 'no payment page within a minute'.
-- WHY:     owner, 2026-12-15, after audit #1 (only the provider's answer ends a try): a try whose start failed (ZainCash down, the
--          page too late) stayed 'pending' for ever. Sara's bill showed "Waiting · 21:04" all night, and each "Try again" on it
--          asked ZainCash for a new payment that nobody could pay. Such a try can never get a page after its minute
--          (fn_online_payment_ref_in_time), so no money can come for it and no provider answer either: ending it ends nothing
--          real. Its "Try again" now stops at 'failed' (PAYMENT_TRY_FAILED) before the provider is asked.
-- SAFE:    no input or answer changes; the procedure is not granted to any login. A try given its page in its minute has its
--          provider_ref and is never touched; the UPDATE checks each row again after waiting for its lock. The tries already
--          stuck are ended by the first run after this update.
-- MATCHES: sql/rpc/wake_payment_sweep.sql
-- TESTS:   sql_test/attack/96_payment_sweep.sql (PS05)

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
  IF public.list_waiting_online_payments() = '[]'::jsonb THEN RETURN; END IF;
  IF pg_catalog.to_regproc('net.http_post') IS NULL OR pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_url USING 'payment_sweep_url';
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_key USING 'payment_sweep_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_url, '{}'::jsonb, pg_catalog.jsonb_build_object('Content-Type', 'application/json', 'x-sweep-key', v_key);
END
$$;
