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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--|         system_error_log Table Definition
--| -----------------------------------------------------------------------------
--|
--| system_error_log:   (DEFINED IN sql/tables/system_error_log.sql)
--| -id (bigint, auto-increment. Numbered by the server that wrote the row. Pushed rows keep the same id on the cloud. Part of the primary key.)
--| -origin (varchar, NOT NULL. 'local' or 'cloud': which server wrote the row. Set by log_system_error from the database setting app.origin.)
--| -id_business (bigint, NOT NULL. The business the error belongs to. Part of the primary key.
--|               Filled by the server from the caller's login or device token, never from the
--|               app. 0 = no business: an error on a customer's own account (adding an address,
--|               editing their profile), which belongs to no business.)
--|   -- Why 0 and not NULL: id_business is part of the primary key, so it cannot be NULL.
--| -table_name  (varchar(60), nullable. The table the error is about, e.g. 'reservation'. Taken
--|               from the "table" key of the guard's DETAIL JSON (ERROR LAYERS RULE). NULL for
--|               errors that are not raised by a guard, e.g. a real bug.)
--| -record_id   (bigint, nullable. The id of that row, e.g. 1234 for bill 1234. Taken from the
--|               "id" key of the guard's DETAIL JSON. NULL when the error names no row.)
--| -id_staff    (bigint, nullable. The staff member who was acting, from the staff login.)
--| -id_customer (uuid, nullable. The customer who was acting, from the customer login
--|               (auth.uid()), never from the app (CUSTOMER FROM LOGIN RULE).)
--|   -- Why these four: with only the business and a message, debugging means reading text
--|   -- and guessing which row it was. With them the admin can filter "every error on bill
--|   -- 1234 of business 7", see who hit it, and go straight to the row.
--| CHECK (id_staff IS NULL OR id_customer IS NULL)
--|   -- one actor at most. Both NULL = the system (sync worker, cron job). Same rule as Log.
--| -error_source (ENUM: 'trigger', 'cron_job', 'reconciliation', 'webhook', 'api', 'sync')
--|   -- 'trigger' = an error raised inside a trigger, logged by the caller after the
--|   --  rollback (WHO LOGS A FAILED ACTION), never by the trigger itself.
--|   -- 'sync' covers every failure logged by the sync pipeline:
--|   --   SYNC_STUCK_ROWS          (health-check: oldest pending row keeps
--|   --                             failing; includes its last_error)
--|   --   SYNC_COMMIT_LOOP         (whole batch rolling back at commit)
--|   --   SYNC_BARRIER_TIMEOUT     (is_lockdown_mode auto-unlocked after
--|   --                             5 min of no progress)
--|   --   SYNC_CLOCK_DRIFT         (local server clock differs from the cloud
--|   --                             by more than 5 minutes)
--|   --   SYNC_TABLE_REFUSED       (a sync push row for a table outside group 1
--|   --                             was dropped; severity 'critical': a forged
--|   --                             request or a bug, SYNC PUSH CHECK)
--|   --   IMAGE_LOST               (a product image file existed only on a
--|   --                             dead local disk; the owner must re-add it. The owner
--|   --                             learns it from the product screen, not from this log,
--|   --                             see DEVELOPER ONLY)
--| -error_code (varchar(50), e.g., SQLSTATE or custom error code)
--| -error_message (text, human-readable description)
--| -error_details (jsonb, containing full stack trace, payload, or mismatch context. For a failed
--|                 call it holds the function name and the exact inputs it was given, e.g.
--|                 {"function":"record_payment","inputs":{"p_id_reservation":1234,"p_amount":5000,
--|                 "p_id_currency":2}}, so the call can be repeated while debugging. Passwords,
--|                 password hashes and tokens are never stored here.)
--| -severity (ENUM: 'info', 'warning', 'critical')
--| -is_resolved (boolean, default false)
--| -created_at (timestamp, default now())
--| -is_synced (this will let us know wether the record was synced or not)
--| -counter (this counter will let is know the order of errors, each business starts from 1 separately for each origin (local and cloud), lock each time till row is inserted, then increment again on new insertion, this will let us know if there is somthing missing. for example if the cloud only
--| recerived 4, 10, which means we have 5-9 missing records in between)
--|
--| PRIMARY KEY (origin, id_business, id)
--|   -- every local server numbers its ids from 1, so id_business must be part of
--|   -- the key or two businesses' rows look like the same row on the cloud.
--|
--| This table exists on both servers (BOTH, NOT SYNCED, WHERE EACH TABLE EXISTS). Local rows reach the cloud by
--| their own path, never through sync_queue, so a stuck business sync never blocks the error logs (SYSTEM
--| ERROR LOG SYNC RULE below). (Replaced: an older note here said it has "its own sync queue"; there is no second queue table.)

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
