-- 0389_error_log_time_indexes
--
-- RUNS ON: both
-- WHAT:    system_error_log gets three indexes on its times: created_at (the Errors page's period), (id_business,
--          created_at) (Shop PCs' "Errors 24 h" per business, one error's last rows) and received_at for the critical rows
--          (the alert job's last 24 hours, 0388).
-- WHY:     Owner, 2026-12-20: rows are never deleted, and every one of those reads went through the whole log, so the admin
--          pages and the 5-minute alert job got slower every month. Example: months from now, Shop PCs counted the whole log
--          once for each PC shown, took many seconds, and showed "No answer".
-- SAFE:    Indexes only: no row and no function changes. They are made in the migration's own transaction (a few seconds
--          while the log is small).
-- MATCHES: sql/tables/system_error_log.sql
-- TESTS:   sql_test/attack/123_admin_readouts.sql (P02)

CREATE INDEX system_error_log_time_idx ON public.system_error_log (created_at);
CREATE INDEX system_error_log_business_time_idx ON public.system_error_log (id_business, created_at);
CREATE INDEX system_error_log_critical_received_idx ON public.system_error_log (received_at) WHERE severity = 'critical';
