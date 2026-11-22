-- 0006_local_only_tables
--
-- RUNS ON: local
-- WHAT:    Creates the table of group 4 (LOCAL ONLY, WHERE EACH TABLE EXISTS): sync_queue. RLS on,
--          no policy and no grant to logins. The function owner may delete 'completed' rows older
--          than 30 days (cleanup).
-- WHY:     Only a hybrid business's local server queues changes for the cloud; the cloud never
--          pushes anywhere, so it has no queue.
-- MATCHES: sql/tables/sync_queue.sql

-- sync_queue (sql/tables/sync_queue.sql)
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

ALTER TABLE public.sync_queue ENABLE ROW LEVEL SECURITY;
GRANT DELETE ON public.sync_queue TO fasolya_api;
