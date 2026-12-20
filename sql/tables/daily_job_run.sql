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
-- USED BY:       the hourly job runner; the admin alert job reads it (fn_admin_find_alerts: nightly_job_missed, 0385).
-- RELATIONSHIPS: business.id → daily_job_run.id_business   (one-to-one)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   -id_business (bigint, PRIMARY KEY, FOREIGN KEY → Business(id). One row per business.)
--   -last_day    (date, NOT NULL. The last local day (Business.timezone) after which the full
--                 nightly check finished. Written ONLY by the hourly job (MISSED NIGHT RULE); no login can
--                 read or write it.)
--   -updated_at  (timestamp. When last_day last moved; for the developer when a business's
--                 checks fall behind.)
--     EXISTS ON: both, not synced (WHERE EACH TABLE EXISTS): each server records only the runs
--     it made itself; a copy from the other server would make it skip a night it never checked.
--     Never deleted (a closed business keeps it, CLOSED BUSINESS RULE).
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/run_daily_jobs.sql (internal: locks the row FOR UPDATE SKIP LOCKED, reads
--                last_day, runs the check, moves last_day)
-- RULES:
--   No row yet (a new business or server): the job creates it with the day before yesterday.
--   RLS on, no policy: no login reads it.
--   daily_job_run  (DEFINED IN sql/tables/daily_job_run.sql; one row per business: the last local day after which the nightly check ran):

CREATE TABLE public.daily_job_run (
  id_business bigint      NOT NULL,
  last_day    date        NOT NULL,
  updated_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT daily_job_run_pkey PRIMARY KEY (id_business),
  -- a business is never deleted, so its job row never loses its parent
  CONSTRAINT daily_job_run_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);
