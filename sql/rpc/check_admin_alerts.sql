-- check_admin_alerts() — a PROCEDURE
--
-- RUNS ON:   cloud only
-- PURPOSE:   The alert job (ADMIN ALERT RULE): pg_cron calls it every 5 minutes. It looks for problems
--            (fn_admin_find_alerts), then, when an alert of the last day still waits for its email or its push, wakes the
--            alert sender (cloud/functions/admin-alert-sender) through pg_net, with the address and key kept in the
--            project's Vault (admin_alert_url, admin_alert_key), as wake_push_sender does. Until both are set (and on a
--            database without pg_net or the Vault, as the tests' and the shop PC's), alerts are still written and shown on
--            the admin app's bell; nothing is emailed or pushed.
--            Why not named admin_: every admin_ function is either an admin's own (it checks the admin login) or listed as
--            granted to nobody; a job is neither.
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    those of fn_admin_find_alerts; admin_alert (read); vault.decrypted_secrets (read)
-- LOCKS:     those of fn_admin_find_alerts
-- CHECKS:    none
-- CALLED BY: pg_cron every 5 minutes ('fasolya-admin-alerts', as the database owner)
-- ACCESS:    a PROCEDURE owned by the database owner, never granted.
-- ERRORS:    none of its own

CREATE PROCEDURE public.check_admin_alerts()
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_url text; v_key text;
BEGIN
  PERFORM public.fn_admin_find_alerts();
  IF NOT EXISTS (SELECT 1 FROM public.admin_alert WHERE (email_sent_at IS NULL OR push_sent_at IS NULL)
                   AND first_at > pg_catalog.now() - interval '1 day') THEN
    RETURN;
  END IF;
  IF pg_catalog.to_regproc('net.http_post') IS NULL OR pg_catalog.to_regclass('vault.decrypted_secrets') IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_url USING 'admin_alert_url';
  EXECUTE 'SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = $1' INTO v_key USING 'admin_alert_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
    USING v_url, '{}'::jsonb, pg_catalog.jsonb_build_object('Content-Type', 'application/json', 'x-admin-alert-key', v_key);
END
$$;
ALTER PROCEDURE public.check_admin_alerts() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.check_admin_alerts() FROM PUBLIC;
