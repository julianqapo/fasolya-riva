-- 0387_error_log_received_at
--
-- RUNS ON: both
-- WHAT:    system_error_log gets received_at: the moment the row reached this database, by its own clock. On the shop PC it
--          is the moment the row was written; on the cloud, for a shop PC's row, the moment its push arrived
--          (push_system_errors never sets it: the column's default does). The rows already saved get their created_at.
-- WHY:     Owner, 2026-12-20: the admin alert job looked for critical errors by created_at, the moment on the shop PC, so a
--          row that reached the cloud more than 24 hours after it happened was never alerted (0388 reads received_at).
--          Example: Riva's shop PC fails critically on Friday at 21:00 and is offline until Sunday at 10:00; its row arrives
--          with created_at Fri 21:00, and the 10:05 look, which reads the last 24 hours, never saw it.
-- SAFE:    A new column with a default, so no saved row can fail it. The rows already saved are given their created_at, the
--          best moment known for them, so the alert job does not take every old error for a new one and email them all.
-- MATCHES: sql/tables/system_error_log.sql
-- TESTS:   sql_test/attack/124_admin_alerts.sql (S09)

ALTER TABLE public.system_error_log ADD COLUMN received_at timestamptz NOT NULL DEFAULT pg_catalog.now();
UPDATE public.system_error_log SET received_at = created_at;
