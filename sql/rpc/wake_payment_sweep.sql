-- wake_payment_sweep() — a PROCEDURE
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 9 (0302): every minute (pg_cron), when a customer's online payment waits
--            without an answer (list_waiting_online_payments), asks the payment sweep (cloud/functions/payment-sweep) to ask
--            the providers, through Supabase's pg_net. The sweep's address and its key are read from the project's Vault
--            ('payment_sweep_url', 'payment_sweep_key'), set once per Supabase project in its dashboard, never in the repo.
--            Without pg_net or those two secrets (a test database, a project not set up yet) it does nothing, and a payment
--            is recorded only when the customer's phone comes back, as before.
--            Why the scheduler (as wake_push_sender): the database cannot ask a provider itself, and a run that failed is
--            simply tried again the next minute.
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    customer_online_payment, business_payment_gateway (read, through list_waiting_online_payments),
--            vault.decrypted_secrets (read)
-- LOCKS:     none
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
  IF public.list_waiting_online_payments() = '[]'::jsonb THEN RETURN; END IF;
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
