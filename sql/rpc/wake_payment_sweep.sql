-- wake_payment_sweep() — a PROCEDURE
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 9 (0302): every minute (pg_cron), when a customer's online payment waits
--            without an answer and is due to be asked (fn_online_payment_due, 0360), asks the payment sweep (cloud/functions/payment-sweep) to ask
--            the providers, through Supabase's pg_net. The sweep's address and its key are read from the project's Vault
--            ('payment_sweep_url', 'payment_sweep_key'), set once per Supabase project in its dashboard, never in the repo.
--            Without pg_net or those two secrets (a test database, a project not set up yet) it does nothing, and a payment
--            is recorded only when the customer's phone comes back, as before.
--            Why the scheduler (as wake_push_sender): the database cannot ask a provider itself, and a run that failed is
--            simply tried again the next minute.
--            First, every minute, it ends each try that never got the provider's page (owner, 2026-12-15, 0345): status
--            'pending', no provider_ref, created over a minute ago becomes 'failed' ("no payment page within a minute"). Such a
--            try can never get a page any more (fn_online_payment_ref_in_time refuses the id after its minute), so the customer
--            cannot pay it and no provider answer can ever come for it. Why: since only the provider's answer ends a try (audit
--            #1), a try whose start failed (the provider down, the page too late) stayed 'pending' for ever: Sara's bill
--            showed "Waiting · 21:04" all night, and each "Try again" on it asked ZainCash for a new payment nobody could pay.
--            It ends nothing that may still get a page: a try given its page in its minute has its provider_ref, and the
--            UPDATE checks the row again after waiting for its lock (set_online_payment_ref holds it).
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    customer_online_payment (update: a try with no page over a minute old becomes 'failed'; read, through
--            fn_online_payment_due, 0360: never through list_waiting_online_payments, which marks what it lists as asked),
--            vault.decrypted_secrets (read)
-- LOCKS:     each try it ends, by compare-and-set (… AND status = 'pending' AND provider_ref IS NULL)
-- CHECKS:    a payment waits; pg_net and both secrets are there
-- CALLED BY: pg_cron every minute, as the database owner (next to wake_push_sender)
-- ACCESS:    a PROCEDURE, not SECURITY DEFINER, owned by the database owner like wake_push_sender (the Vault is readable
--            only by it); never granted to logins.
-- ERRORS:    none

CREATE PROCEDURE public.wake_payment_sweep()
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
