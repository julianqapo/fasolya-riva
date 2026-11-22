-- system_error_log:
-- -origin
-- -id_business
-- -id
-- -table_name
-- -record_id
-- -id_staff
-- -id_customer
-- -error_source
-- -error_code
-- -error_message
-- -error_details
-- -severity
-- -is_resolved
-- -created_at
-- -is_synced
-- -counter
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       The developer's error log: failed actions (logged by the caller after the
--                rollback), cron job failures, reconciliation corrections, sync problems. Never
--                shown to owners, staff or customers (DEVELOPER ONLY). Local rows reach the cloud
--                by their own worker, never through sync_queue (SYSTEM ERROR LOG SYNC RULE).
-- USED BY:       the local server and the cloud API (log_system_error after a failed call), the
--                cron jobs and reconciliations, the sync worker, the log worker
--                (push_system_errors). No page reads it.
-- RELATIONSHIPS: none enforced. id_business is 0 for an error on a customer's own account, so it
--                has no foreign key; id_staff and id_customer name the actor without a key.
-- FIELDS:
--   origin         (varchar(5)) 'local' or 'cloud': which server wrote the row (app.origin)
--   id_business    (bigint) the business the error belongs to; 0 = no business
--   id             (bigint) numbered by the server that wrote it; a pushed row keeps its id
--   table_name     (varchar(60)) from the guard's DETAIL JSON "table"; NULL for a real bug
--   record_id      (bigint) from the DETAIL JSON "id"; NULL when no row is named
--   id_staff       (bigint) the staff member acting, from the login
--   id_customer    (uuid) the customer acting, from the login (auth.uid())
--   error_source   (error_source: trigger | cron_job | reconciliation | webhook | api | sync)
--   error_code     (varchar(50)) the DETAIL code (e.g. OVERPAY), else the SQLSTATE
--   error_message  (text) the message for the developer
--   error_details  (jsonb) {"function": ..., "inputs": {...}} or the mismatch context. Never
--                  passwords, hashes, tokens, chat text, or a customer's phone or address
--   severity       (error_severity: info | warning | critical) guard errors are 'info'
--   is_resolved    (boolean) the developer marks it handled
--   created_at     (timestamptz)
--   is_synced      (boolean) local rows: true once the cloud confirmed it (SYSTEM ERROR LOG SYNC RULE)
--   counter        (bigint) 1, 2, 3 … per (origin, id_business), with no gaps, so a missing
--                  pushed row shows as a gap
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/log_system_error.sql (internal; the only writer besides the log push),
--                rpc/push_system_errors.sql (cloud: the active local server pushes its rows)
-- RULES:
--   PRIMARY KEY (origin, id_business, id). Why: every local server numbers from 1, so without
--     origin and the business two servers' rows would look like the same row on the cloud.
--   UNIQUE (origin, id_business, counter): the counter has no repeats.
--   CHECK one actor at most (id_staff or id_customer, or neither = the system). Same as Log.
--   CHECK id_business >= 0.
--   Never written inside a transaction that is about to fail (WHO LOGS A FAILED ACTION).
--   RLS on, no policy: no login can read it (DEVELOPER ONLY). The developer reads it on the
--     cloud with admin access.

CREATE TABLE public.system_error_log (
  origin        varchar(5)   NOT NULL,
  id_business   bigint       NOT NULL,
  id            bigserial    NOT NULL,
  table_name    varchar(60)  NULL,
  record_id     bigint       NULL,
  id_staff      bigint       NULL,
  id_customer   uuid         NULL,
  error_source  public.error_source   NOT NULL,
  error_code    varchar(50)  NOT NULL,
  error_message text         NOT NULL,
  error_details jsonb        NOT NULL DEFAULT '{}'::jsonb,
  severity      public.error_severity NOT NULL,
  is_resolved   boolean      NOT NULL DEFAULT false,
  created_at    timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  is_synced     boolean      NOT NULL DEFAULT false,
  counter       bigint       NOT NULL,
  CONSTRAINT system_error_log_pkey PRIMARY KEY (origin, id_business, id),
  CONSTRAINT system_error_log_counter_key UNIQUE (origin, id_business, counter),
  CONSTRAINT system_error_log_origin_check CHECK (origin IN ('local', 'cloud')),
  CONSTRAINT system_error_log_business_check CHECK (id_business >= 0),
  CONSTRAINT system_error_log_counter_check CHECK (counter > 0),
  CONSTRAINT system_error_log_one_actor_check CHECK (id_staff IS NULL OR id_customer IS NULL)
);

CREATE INDEX system_error_log_push_idx
  ON public.system_error_log (id_business, counter) WHERE origin = 'local' AND NOT is_synced;
