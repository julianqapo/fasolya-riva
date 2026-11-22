-- sync_queue:
-- -id
-- -id_business
-- -table_name
-- -record_id
-- -op
-- -payload
-- -status
-- -attempts
-- -last_attempt_at
-- -last_error
-- -created_at
-- -updated_at
-- -completed_at
-- -next_attempt_at
--
-- EXISTS ON:     local only
-- PURPOSE:       Hybrid mode: every change to a synced table on the local server, in commit
--                order, as a full copy of the row, waiting to be pushed to the cloud. Rows are
--                pushed strictly in id order and retried forever (SYNC RULES, RETRY RULE).
-- USED BY:       the enqueue trigger a_sync_enqueue (writes), the sync worker (reads, marks done),
--                the cleanup job, the UNSENT CHANGES screen.
-- RELATIONSHIPS: none enforced (record_id is the id of a row in table_name of id_business)
-- FIELDS:
--   id               (bigint) THE order: pushed strictly by id
--   id_business      (bigint) the business (one per local server)
--   table_name       (varchar(60)) the synced table
--   record_id        (bigint) the row's id column
--   op               (sync_op: upsert | delete)
--   payload          (jsonb) the full row at that moment (to_jsonb), never a delta
--   status           (sync_status: pending | in_progress | completed) no 'failed': a failing
--                    row stays pending and is retried (RETRY RULE)
--   attempts         (integer) push tries
--   last_attempt_at  (timestamptz)
--   last_error       (text) SQLSTATE and message of the last failure
--   created_at, updated_at, completed_at (timestamptz)
--   next_attempt_at  (timestamptz) backoff: 10s, 30s, 1 min, 2 min, then every 5 min
-- TRIGGERS:      none (it is written by the enqueue trigger of the synced tables)
-- FUNCTIONS:     triggers/fn_sync_enqueue.sql (writes), the sync worker (a server job, its own role),
--                rpc/cleanup_sync_queue.sql
-- RULES:
--   No unique rule on (id_business, table_name, record_id): every change adds a new row
--     (NO COALESCING RULE).
--   May be hard-deleted: 'completed' rows older than 30 days.
--   RLS on, no policy: no login reads it.

CREATE TABLE public.sync_queue (
  id              bigserial   NOT NULL,
  id_business     bigint      NOT NULL,
  table_name      varchar(60) NOT NULL,
  record_id       bigint      NOT NULL,
  op              public.sync_op     NOT NULL DEFAULT 'upsert',
  payload         jsonb       NOT NULL,
  status          public.sync_status NOT NULL DEFAULT 'pending',
  attempts        integer     NOT NULL DEFAULT 0,
  last_attempt_at timestamptz NULL,
  last_error      text        NULL,
  created_at      timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at      timestamptz NOT NULL DEFAULT pg_catalog.now(),
  completed_at    timestamptz NULL,
  next_attempt_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT sync_queue_pkey PRIMARY KEY (id),
  CONSTRAINT sync_queue_attempts_check CHECK (attempts >= 0),
  CONSTRAINT sync_queue_completed_check CHECK ((status = 'completed') = (completed_at IS NOT NULL))
);

CREATE INDEX sync_queue_record_idx ON public.sync_queue (id_business, table_name, record_id);
CREATE INDEX sync_queue_due_idx ON public.sync_queue (id_business, status, next_attempt_at, id)
  WHERE status IN ('pending', 'in_progress');
CREATE INDEX sync_queue_completed_idx ON public.sync_queue (id_business, status, completed_at)
  WHERE status = 'completed';
CREATE INDEX sync_queue_retrying_idx ON public.sync_queue (id_business, status, attempts)
  WHERE status = 'pending' AND attempts >= 10;
