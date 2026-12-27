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
-- -received_at
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       The developer's error log: failed actions (logged by the caller after the
--                rollback), cron job failures, reconciliation corrections, sync problems. Never
--                shown to owners, staff or customers (DEVELOPER ONLY). Local rows reach the cloud
--                by their own worker, never through sync_queue (SYSTEM ERROR LOG SYNC RULE).
-- USED BY:       the local server and the cloud API (log_system_error after a failed call), the
--                cron jobs and reconciliations, the sync worker, the log worker
--                (push_system_errors), and the admin app Errors / Shop PCs / Alerts pages
--                (admin_list_errors, admin_error_rows, fn_admin_find_alerts, 0384–0388). No business page reads it.
-- RELATIONSHIPS: none enforced. id_business is 0 for an error on a customer's own account, so it
--                has no foreign key; id_staff and id_customer name the actor without a key.
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   -origin (varchar, NOT NULL. 'local' or 'cloud': which server wrote the row. Set by log_system_error from the database setting app.origin.)
--   -id_business (bigint, NOT NULL. The business the error belongs to. Part of the primary key.
--                 Filled by the server from the caller's login or device token, never from the
--                 app. 0 = no business: an error on a customer's own account (adding an address,
--                 editing their profile), which belongs to no business.)
--     Why 0 and not NULL: id_business is part of the primary key, so it cannot be NULL.
--   -id (bigint, auto-increment. Numbered by the server that wrote the row. Pushed rows keep the same id on the cloud. A new shop PC carries on after the old one's: carry_on_system_errors. Part of the primary key.)
--   -table_name  (varchar(60), nullable. The table the error is about, e.g. 'reservation'. Taken
--                 from the "table" key of the guard's DETAIL JSON (ERROR LAYERS RULE). NULL for
--                 errors that are not raised by a guard, e.g. a real bug.)
--   -record_id   (bigint, nullable. The id of that row, e.g. 1234 for bill 1234. Taken from the
--                 "id" key of the guard's DETAIL JSON. NULL when the error names no row.)
--   -id_staff    (bigint, nullable. The staff member who was acting, from the staff login.)
--   -id_customer (uuid, nullable. The customer who was acting, from the customer login
--                 (auth.uid()), never from the app (CUSTOMER FROM LOGIN RULE).)
--     Why these four: with only the business and a message, debugging means reading text
--     and guessing which row it was. With them the admin can filter "every error on bill
--     1234 of business 7", see who hit it, and go straight to the row.
--   -error_source (ENUM: 'trigger', 'cron_job', 'reconciliation', 'webhook', 'api', 'sync')
--     'trigger' = an error raised inside a trigger, logged by the caller after the
--      rollback (WHO LOGS A FAILED ACTION), never by the trigger itself.
--     'sync' covers every failure logged by the sync pipeline:
--       SYNC_STUCK_ROWS          (health-check: oldest pending row keeps
--                                 failing; includes its last_error)
--       SYNC_COMMIT_LOOP         (whole batch rolling back at commit)
--       SYNC_BARRIER_TIMEOUT     (is_lockdown_mode auto-unlocked after
--                                 5 min of no progress)
--       SYNC_CLOCK_DRIFT         (local server clock differs from the cloud
--                                 by more than 5 minutes; once a day while it lasts,
--                                 'warning'; LOCAL CLOCK RULE, shop-pc/server/src/computer/clock.ts)
--       SYNC_TABLE_REFUSED       (a sync push row for a table outside group 1
--                                 was dropped; severity 'critical': a forged
--                                 request or a bug, SYNC PUSH CHECK)
--       IMAGE_LOST               (a product image file existed only on a
--                                 dead local disk; the owner must re-add it. The owner
--                                 learns it from the product screen, not from this log,
--                                 see DEVELOPER ONLY)
--     'cron_job' also covers the shop PC's own timed work:
--       CERTIFICATE_NOT_RENEWED  (its certificate has fewer than 20 days left, or it has none, and
--                                 renewing fails; once a day, 'critical' in the last 7 days;
--                                 shop-pc/server/src/cloud/errorlog.ts)
--       PORT_BUSY                (another program holds the port of its setup page; once per start,
--                                 'warning'; the rest works on; shop-pc/server/src/network/port.ts)
--       PROGRAM_ERROR            (a failure nobody foresaw, in a request, a live message or a background job:
--                                 that one was refused and the program went on; once an hour per cause,
--                                 'critical'; shop-pc/server/src/tablets/guard.ts)
--       DATABASE_AWAY            (the PC's own database did not answer: it restarted for its fixes, or crashed;
--                                 once an hour per cause, 'warning', written once it answers again, with the moment in
--                                 error_details.at; shop-pc/server/src/database/db.ts, guard.ts)
--       DATABASE_BUSY            (the same, but the database answered and was only too busy: every connection at work for
--                                 longer than a request waits; 'warning', as DATABASE_AWAY; shop-pc/server/src/database/db.ts)
--       DATABASE_RESTARTED       (the PC's own database had stopped, and the program started it again; Windows only; each
--                                 time, 'warning', with the moment in error_details.at;
--                                 shop-pc/server/src/database/database-watch.ts)
--   -error_code (varchar(50), e.g., SQLSTATE or custom error code)
--     The DETAIL code (e.g. OVERPAY) of a guard error, else the SQLSTATE.
--     CUSTOMER_ERRORS_LIMIT ('api', 'warning'): this customer's 21st failed call in an hour; the ones after it are not
--     kept (ERROR FLOOD RULE, log_system_error, 0396).
--   -error_message (text, human-readable description)
--   -error_details (jsonb, containing full stack trace, payload, or mismatch context. For a failed
--                   call it holds the function name and the exact inputs it was given, e.g.
--                   {"function":"record_payment","inputs":{"p_id_reservation":1234,"p_amount":5000,
--                   "p_id_currency":2}}, so the call can be repeated while debugging. Passwords,
--                   password hashes and tokens are never stored here.)
--     Never passwords, hashes, tokens, chat text, or a customer's phone or address.
--   -severity (ENUM: 'info', 'warning', 'critical')
--     Guard errors are 'info'.
--   -is_resolved (boolean, default false)
--     The developer marks it handled.
--   -created_at (timestamp, default now())
--   -is_synced (this will let us know wether the record was synced or not)
--     Type: boolean.
--     Local rows: true once the cloud confirmed it (SYSTEM ERROR LOG SYNC RULE).
--   -counter (this counter will let is know the order of errors, each business starts from 1 separately for each origin (local and cloud), lock each time till row is inserted, then increment again on new insertion, this will let us know if there is somthing missing. for example if the cloud only
--     Type: bigint.
--     No gaps, so a missing pushed row shows as a gap.
--   -received_at (timestamptz, NOT NULL, default now(), 0387. The moment the row reached this database, by its own clock:
--                 on the shop PC, when it was written; on the cloud, for a shop PC's row, when its push arrived. No function
--                 sets it, so a shop PC can never send its own: push_system_errors leaves it to the default. The rows saved
--                 before 0387 got their created_at.)
--     Why: created_at is when the error happened on the shop PC, which can be days before the cloud gets it. The admin
--     alert job (fn_admin_find_alerts) reads received_at. Example: Riva's PC fails critically on Friday at 21:00 and is
--     offline until Sunday at 10:00; its row arrives with created_at Fri 21:00 and received_at Sun 10:00, and is alerted
--     at 10:05; read by created_at, it was already older than the job's 24 hours.
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/log_system_error.sql (internal; the only writer besides the log push),
--                rpc/push_system_errors.sql (cloud: the active local server pushes its rows),
--                rpc/next_system_errors.sql and rpc/mark_system_errors_synced.sql (local: the log worker reads the
--                rows to push and marks them sent, 0166), rpc/carry_on_system_errors.sql (local: a new PC's unsent rows numbered
--                after the cloud's highest, 0203), rpc/check_stale_sync_queue.sql (local: reads it so each
--                SYNC_STUCK_ROWS row is written once), rpc/sync_barrier_progress.sql and rpc/sync_barrier_end.sql (local:
--                SYNC_BARRIER_TIMEOUT, SYNC_CHECKSUM_MISMATCH with "switch": true and the request it refuses,
--                "switch_requested_at", 0326; the refusal not written since 2026-12-19), rpc/sync_barrier_lock.sql (local: reads that row, matched by that request),
--                rpc/fn_shop_pc_health.sql (cloud: reads it for SWITCH_REFUSED, 0327, 0382),
--                rpc/mark_product_image_lost.sql (local: IMAGE_LOST, through log_system_error)
--                rpc/admin_list_errors.sql and rpc/admin_error_rows.sql (cloud: the admin app reads it, 0384),
--                rpc/fn_admin_find_alerts.sql (cloud: reads the critical rows for the admin alerts by received_at, 0385, 0388)
-- RULES:
--   PRIMARY KEY (origin, id_business, id). Why: every local server numbers from 1, so without
--     origin and the business two servers' rows would look like the same row on the cloud.
--   UNIQUE (origin, id_business, counter): the counter has no repeats.
--   CHECK id_business >= 0.
--   Never written inside a transaction that is about to fail (WHO LOGS A FAILED ACTION).
--   RLS on, no policy: no business or customer login can read it (DEVELOPER ONLY). Fasolya's admin app reads it on
--     the cloud through admin_list_errors / admin_error_rows / fn_admin_find_alerts (0384–0388).
--           system_error_log Table Definition
--   ---------------------------------------------------------------------------
--
--   CHECK (id_staff IS NULL OR id_customer IS NULL)
--     one actor at most. Both NULL = the system (sync worker, cron job). Same rule as Log.
--   recerived 4, 10, which means we have 5-9 missing records in between)
--
--   PRIMARY KEY (origin, id_business, id)
--     every local server numbers its ids from 1, so id_business must be part of
--     the key or two businesses' rows look like the same row on the cloud.
--
--   This table exists on both servers (BOTH, NOT SYNCED, WHERE EACH TABLE EXISTS). Local rows reach the cloud by
--   their own path, never through sync_queue, so a stuck business sync never blocks the error logs (SYSTEM
--   ERROR LOG SYNC RULE below). (Replaced: an older note here said it has "its own sync queue"; there is no second queue table.)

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
  received_at   timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT system_error_log_pkey PRIMARY KEY (origin, id_business, id),
  CONSTRAINT system_error_log_counter_key UNIQUE (origin, id_business, counter),
  CONSTRAINT system_error_log_origin_check CHECK (origin IN ('local', 'cloud')),
  CONSTRAINT system_error_log_business_check CHECK (id_business >= 0),
  CONSTRAINT system_error_log_counter_check CHECK (counter > 0),
  CONSTRAINT system_error_log_one_actor_check CHECK (id_staff IS NULL OR id_customer IS NULL)
);

CREATE INDEX system_error_log_push_idx
  ON public.system_error_log (id_business, counter) WHERE origin = 'local' AND NOT is_synced;
-- the reads by time (0389): the admin Errors page's period (created_at), a business's errors in the last 24 hours on Shop PCs
-- and one error's last rows (id_business, created_at), and the alert job's critical rows that reached the cloud in the last
-- 24 hours (received_at). Why: rows are never deleted, so without them each of those reads went through the whole log, and
-- the admin pages and the 5-minute alert job got slower every month.
CREATE INDEX system_error_log_time_idx ON public.system_error_log (created_at);
CREATE INDEX system_error_log_business_time_idx ON public.system_error_log (id_business, created_at);
CREATE INDEX system_error_log_critical_received_idx ON public.system_error_log (received_at) WHERE severity = 'critical';
-- one customer's last hour, counted before each of their rows is saved (ERROR FLOOD RULE, 0396)
CREATE INDEX system_error_log_customer_time_idx ON public.system_error_log (id_customer, created_at) WHERE id_customer IS NOT NULL;
