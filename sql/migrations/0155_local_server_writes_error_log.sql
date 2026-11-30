-- 0155_local_server_writes_error_log
--
-- RUNS ON: local
-- WHAT:    The local server program's role, fasolya_local_server, may call log_system_error on the local database.
-- WHY:     WHO LOGS A FAILED ACTION (sql/RULES.md): the local server catches every failed staff call and writes it to the
--          developer's error log, after the database undid the action, in a new transaction. No role the server program
--          can use was allowed to call log_system_error, so every failure on a shop PC went unlogged.
--          Example: Riva's USD rate is missing, every dollar payment fails, the cashier retries for a week, and nobody
--          learns of it.
--          Local only: on the cloud, fasolya_local_server is a shop PC's device token, a login, and a login must never
--          write the log, because it could flood the log with fake alerts. The shop PC's program already acts as this
--          role on its own database (approve_online_order, the nightly cleanups, mark_lines_printed).
--          Needs 0154: the function writes the log with its owner's rights, never the caller's.
-- MATCHES: sql/rpc/log_system_error.sql (ACCESS), sql/RULES.md (WHO LOGS A FAILED ACTION)
GRANT EXECUTE ON FUNCTION public.log_system_error(bigint, public.error_source, text, text, jsonb, public.error_severity,
  text, bigint, bigint, uuid) TO fasolya_local_server;
