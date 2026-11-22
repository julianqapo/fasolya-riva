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

CREATE TABLE public.daily_job_run (
  id_business bigint      NOT NULL,
  last_day    date        NOT NULL,
  updated_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT daily_job_run_pkey PRIMARY KEY (id_business),
  -- a business is never deleted, so its job row never loses its parent
  CONSTRAINT daily_job_run_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);
