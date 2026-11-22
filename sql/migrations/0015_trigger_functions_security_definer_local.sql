-- 0015_trigger_functions_security_definer_local
--
-- RUNS ON: local
-- WHAT:    Every trigger function now runs with its owner's rights (SECURITY DEFINER, owner fasolya_api).
-- WHY:     A deferred trigger (trg_reservation_check_balance) runs at COMMIT, after the function that
--          caused it has returned, so it ran with the login's rights and could not even raise its own
--          error. The design notes already say triggers run with security definer privileges
--          (RLS section, Trigger Bypass). Found by sql_test/10_bill_flow.sql.
-- MATCHES: sql/triggers/<name>.sql for each function below.

ALTER FUNCTION public.fn_sync_enqueue() SECURITY DEFINER;
