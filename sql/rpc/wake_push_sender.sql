-- wake_push_sender() — a PROCEDURE
--
-- RUNS ON:   cloud only
-- PURPOSE:   PUSH RULE point 5: every 10 seconds (pg_cron), when a notification is waiting, asks the push sender
--            (cloud/functions/push-sender) to send, through Supabase's pg_net. The sender's address and its key are read
--            from the project's Vault ('push_sender_url', 'push_sender_key'), set once per Supabase project in its
--            dashboard, never in the repo. Without pg_net or those two secrets (a test database, a project not set up yet)
--            it does nothing, and the rows wait.
--            Why the scheduler and not a trigger: one place wakes the sender, a run that failed is simply tried again, and
--            no trigger ever waits on the internet. A notification leaves within about 10 seconds.
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    push_outbox (read), vault.decrypted_secrets (read)
-- LOCKS:     none
-- CHECKS:    a row waits; pg_net and both secrets are there
-- CALLED BY: pg_cron every 10 seconds, as the database owner (next to run_cloud_hourly_jobs)
-- ACCESS:    a PROCEDURE, not SECURITY DEFINER, owned by the database owner like run_cloud_hourly_jobs (the Vault is
--            readable only by it; every function is fasolya_api's, P04); never granted to logins.
-- ERRORS:    none

CREATE PROCEDURE public.wake_push_sender()
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_url text; v_key text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.push_outbox WHERE sent_at IS NULL AND created_at > pg_catalog.now() - interval '1 day'
                   AND (claimed_at IS NULL OR claimed_at < pg_catalog.now() - interval '2 minutes')) THEN
    RETURN;
  END IF;
  IF pg_catalog.to_regproc('net.http_post') IS NULL OR pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_url USING 'push_sender_url';
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_key USING 'push_sender_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_url, '{}'::jsonb, pg_catalog.jsonb_build_object('Content-Type', 'application/json', 'x-push-key', v_key);
END
$$;
ALTER PROCEDURE public.wake_push_sender() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.wake_push_sender() FROM PUBLIC;
