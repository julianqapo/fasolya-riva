-- 0154_log_system_error_definer
--
-- RUNS ON: both
-- WHAT:    log_system_error runs as its owner (SECURITY DEFINER), like every function a role other than its owner may
--          call (RPC ONLY RULE, point 3).
-- WHY:     It ran with its caller's rights, which worked only because every caller so far was its owner or a function
--          the owner runs. 0155 lets the local server program's role call it, and that role has no right on
--          system_error_log (it must never write a table directly: RPC ONLY RULE), so the write was refused and the
--          failure went unlogged. Example: the shop PC catches a failed payment, calls log_system_error, and gets
--          "permission denied for table system_error_log". Nothing else changes: the owner already had these rights,
--          and no login is granted the function.
-- MATCHES: sql/rpc/log_system_error.sql
ALTER FUNCTION public.log_system_error(bigint, public.error_source, text, text, jsonb, public.error_severity, text,
  bigint, bigint, uuid) SECURITY DEFINER;
