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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--|         SYNC QUEUE (Mode A only, lives on the LOCAL server)
--| #############################################################################
--|
--| No sync_table_order table. There is one ordered stream of writes, not
--| N priority lanes — see sync_queue.id ORDER GUARANTEE and SYNC BATCH RULE, ORDER for why FIFO is already correct.
--|
--| sync_queue:   (DEFINED IN sql/tables/sync_queue.sql)
--|
--| -id                (bigserial. local sequence, never synced. THE order of the queue:
--|                     rows are pushed strictly in id order.
--|                     ORDER GUARANTEE: queue ids are assigned in commit order because the
--|                     enqueue trigger takes pg_advisory_xact_lock(id_business) first, so no
--|                     row can commit with a lower id after a higher id was already pushed,
--|                     and a parent row is always pushed before the child that depends on it.)
--|   -- No separate counter column. Why: an older version had both id and counter, numbered at
--|   -- the same moment under the same lock, so always in the same order; the worker rules
--|   -- ordered by id while the cleanup rule named counter, and a builder could not tell which
--|   -- was the real order.
--| -id_business       (bigint, NOT NULL.)
--| -table_name        (varchar(60), NOT NULL. Which cloud table this row targets.)
--| -record_id         (bigint, NOT NULL. The `id` column of the source row.)
--| -op                (enum: 'upsert', 'delete', NOT NULL, default 'upsert'.
--|                     'delete' when the local row was deleted. The push then
--|                     deletes the row on the cloud by its primary key.)
--| -payload           (jsonb, NOT NULL. Full row snapshot as of the last local
--|                     write: to_jsonb(NEW), or to_jsonb(OLD) for a delete.
--|                     Never a delta.)
--| -status            (enum: 'pending', 'in_progress', 'completed',
--|                     NOT NULL, default 'pending')
--|                     -- there is no 'failed' state: a failing row stays
--|                     -- 'pending' and is retried forever (see RETRY RULE).
--| -attempts          (int, NOT NULL, default 0. Bumped on every push try by the sync worker.)
--| -last_attempt_at   (timestamptz, nullable.)
--| -last_error        (text, nullable. SQLSTATE + message from last failure.)
--| -created_at        (timestamptz, NOT NULL, default now.)
--| -updated_at        (timestamptz, NOT NULL, default now. Bumped on every status change.)
--| -completed_at      (timestamptz, nullable. Set when status → 'completed'.)
--| -next_attempt_at   (timestamptz, NOT NULL, default now. Backoff schedule.)
--| -- no sync_priority column. FIFO by id is the entire ordering rule.
--| -- See sync_queue.id ORDER GUARANTEE and SYNC BATCH RULE, ORDER for why this is sufficient.
--|
--| PRIMARY KEY (id)
--|
--| INDEX (id_business, table_name, record_id)
--|   -- NOT unique. There is no coalescing: every INSERT, UPDATE or DELETE on a
--|   -- synced table adds a NEW sync_queue row (see NO COALESCING RULE).
--|   -- Rows are pushed strictly in id order. A 'completed' row is
--|   -- final. If a worker crashes and leaves a row 'in_progress', the
--|   -- next worker resets it to 'pending' after it gets the worker lock
--|   -- (see SYNC BATCH RULE).
--|
--| INDEX (id_business, status, next_attempt_at, id)
--|   WHERE status IN ('pending','in_progress')   -- sync worker hot path
--|
--| INDEX (id_business, status, completed_at)
--|   WHERE status = 'completed'                  -- cleanup / audit
--|
--| INDEX (id_business, status, attempts)
--|   WHERE status = 'pending' AND attempts >= 10 -- admin dashboard: rows in
--|                                               -- persistent retry (see
--|                                               -- SYNC RULES Rule 5)
--|
--| Enqueue trigger— created only on the LOCAL server (it writes sync_queue, LOCAL ONLY), on every
--| table in group 1, BOTH, SYNCED (WHERE EACH TABLE EXISTS): AFTER INSERT OR UPDATE OR DELETE.
--| No other table gets it.
--|
--|
--|   Implementation: create the trigger only on the tables of group 1, and only on the local server.
--|     CREATE TRIGGER a_sync_enqueue
--|       AFTER INSERT OR UPDATE OR DELETE ON <table>
--|       FOR EACH ROW
--|       EXECUTE FUNCTION fn_sync_enqueue();
--|   ENQUEUE FIRST RULE (closed decision): the enqueue trigger is named a_sync_enqueue on every
--|   table (a trigger name only has to be unique per table), and every other trigger name starts
--|   with trg_ or fn_. Postgres runs a table's AFTER row triggers in alphabetical order of their
--|   names, so a_sync_enqueue always queues the saved row BEFORE any other trigger of that table
--|   writes rows that point to it.
--|     Why: the queue is sent strictly in id order, so a row that points to another must get the
--|     higher id. Two triggers create rows that point to the row just saved: trg_currency_create_summaries
--|     (a new currency's business_summary and business_supplier_summary rows) and
--|     trg_supplier_create_business_supplier_summary (a new supplier's summary rows). Named
--|     trg_<table>_sync_enqueue, the enqueue ran after them ('c' sorts before 's'), so the queue held
--|     the USD drawer row as id 5 and the USD currency as id 6. In the app.sync_push fallback the
--|     cloud checks foreign keys, refused id 5 on every retry, and every row after it waited: the
--|     cloud froze from the moment the owner added dollars. With a_sync_enqueue, USD is id 5 and its
--|     drawer row id 6.
--|     Deletes keep the right order too: an ON DELETE CASCADE runs through the database's own
--|     foreign key triggers (named RI_ConstraintTrigger_..., capital letters sort before a), so a
--|     deleted currency's summary rows are queued, and deleted on the cloud, before the currency.
--|     Checked: no other trigger creates rows that point to the row it fires for. The others only
--|     update rows that already exist (the bill's totals and paid, stock, invoices, summaries,
--|     debts, order tracking), or write history rows that point to the product or the currency, not
--|     to the saved row (product_price_history, exchange_rate_history), so their order does not
--|     matter. Rows a function saves in separate statements (an order line, then its stock
--|     movements and split lines) are queued in that statement order.
--|     Queue ids may have gaps: a save that is undone does not give back the number it took, so
--|     1, 2, 4 can happen when save 3 failed. Nothing is lost: the worker sends by order,
--|     it never counts the numbers.
--|     (Replaced: the trigger was named trg_<table>_sync_enqueue.)
--|   Why not a WHEN clause that lists the excluded tables: a trigger's WHEN can
--|   only read the row (OLD / NEW), not TG_TABLE_NAME, so Postgres rejects it.
--|
--|   TABLE NAME RULE: every table is created WITHOUT quotes, so its real name is
--|   lowercase (business, log, reservation, invoice). This document writes some
--|   names with a capital letter (Business, Log) only for readability.
--|   Why: TG_TABLE_NAME, sync_queue.table_name and the push all use the real
--|   name. A table created as "Business" in quotes would have to be written with
--|   that exact case everywhere, and the sync push would fail to find it.
--|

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
