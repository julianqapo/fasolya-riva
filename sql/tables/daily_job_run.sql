-- daily_job_run:
-- -id_business
-- -last_day
-- -updated_at
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       The last local day after which the nightly full check (reconciliations, then
--                the monthly snapshots) finished for a business on this server. The hourly job
--                runs a business whose last_day is before yesterday, so a night the server was
--                off is made up as soon as it is back (MISSED NIGHT RULE).
-- USED BY:       the hourly job runner only.
-- RELATIONSHIPS: business.id → daily_job_run.id_business   (one-to-one)
-- FIELDS:
--   id_business  (bigint) the business
--   last_day     (date) the last local day (business.timezone) checked; written only by the job
--   updated_at   (timestamptz) when last_day last moved, for the developer
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/run_daily_jobs.sql (internal: locks the row FOR UPDATE SKIP LOCKED, reads
--                last_day, runs the check, moves last_day)
-- RULES:
--   PRIMARY KEY (id_business): one row per business.
--   Not synced: each server records only the nights it checked itself. Why: a copy from the
--     other server would make it skip a night it never checked.
--   No row yet (a new business or server): the job creates it with the day before yesterday.
--   Never deleted (a closed business keeps it, CLOSED BUSINESS RULE).
--   RLS on, no policy: no login reads it.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| daily_job_run  (DEFINED IN sql/tables/daily_job_run.sql; one row per business: the last local day after which the nightly check ran):
--| -id_business (bigint, PRIMARY KEY, FOREIGN KEY → Business(id). One row per business.)
--| -last_day    (date, NOT NULL. The last local day (Business.timezone) after which the full
--|               nightly check finished. Written ONLY by the hourly job (MISSED NIGHT RULE); no login can
--|               read or write it.)
--| -updated_at  (timestamp. When last_day last moved; for the developer when a business's
--|               checks fall behind.)
--|   EXISTS ON: both, not synced (WHERE EACH TABLE EXISTS): each server records only the runs
--|   it made itself; a copy from the other server would make it skip a night it never checked.
--|   Never deleted (a closed business keeps it, CLOSED BUSINESS RULE).
--| - Where it runs: only on the source of truth of each business. The local server runs it for its own (hybrid) business. The cloud runs it only for businesses with sync_type = 'cloud' and skips hybrid businesses, whose corrections reach the cloud through normal sync. The same applies to every cron job that writes data (snapshots included).
--| - Error Handling & Logging: Reconciliation functions must run inside explicit transactions, record every correction in BOTH places (a `Log` row with id_staff and id_customer NULL = the system, as the row's change history; and a `system_error_log` row with error_source 'reconciliation', as the developer's alert, see the alerting section below), return a summary of what they corrected on success, and RAISE on failure (ERROR LAYERS RULE: the { status, message, data } format is added by the server, not by the function).

CREATE TABLE public.daily_job_run (
  id_business bigint      NOT NULL,
  last_day    date        NOT NULL,
  updated_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT daily_job_run_pkey PRIMARY KEY (id_business),
  -- a business is never deleted, so its job row never loses its parent
  CONSTRAINT daily_job_run_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);
