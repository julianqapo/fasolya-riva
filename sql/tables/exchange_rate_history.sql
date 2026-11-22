-- exchange_rate_history:
-- -id
-- -id_business
-- -id_currency_from
-- -id_currency_to
-- -rate
-- -id_staff
-- -changed_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Every rate ever set, in order: the audit trail of exchange_rate. Append-only.
-- USED BY:       reports ("rate on a past date"); written only by its trigger.
-- RELATIONSHIPS:
--   currency(id_business, id) → exchange_rate_history(id_business, id_currency_from / id_currency_to)
--   staff(id_business, id) → exchange_rate_history(id_business, id_staff)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                (bigint) row number
--   id_business       (bigint) the business
--   id_currency_from  (bigint) the other currency
--   id_currency_to    (bigint) the base currency
--   -rate (NUMERIC(30, 15), CHECK (rate > 0): the history can never hold a rate the current rate
--          cannot)
--   -id_staff (nullable. who changed it; NULL for system-triggered changes)
--     Type: bigint.
--   -changed_at (timestamp)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_exchange_rate_history_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_exchange_rate_history_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_exchange_rate_history_immutable  BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     triggers/fn_exchange_rate_history.sql (the only writer)
-- RULES:
--   CHECK rate a real number (not NaN or ±Infinity). Why: NaN orders above every number, so it passes
--     every "> 0" check. Example: damage of NaN cans made the stock NaN, and then 50,000 cans sold from 10 (0039).
--   PRIMARY KEY (id_business, id)
--
--   UPDATE and DELETE are blocked by trg_exchange_rate_history_immutable → fn_raise_immutable.
--
--   Trigger on exchange_rate (INSERT or UPDATE):
--     INSERT INTO exchange_rate_history (id_business, id_currency_from, id_currency_to, rate, id_staff, changed_at)
--     VALUES (NEW.id_business, NEW.id_currency_from, NEW.id_currency_to, NEW.rate, NEW.updated_by_staff, now())
--
--   Rules:
--     - exchange_rate holds exactly one row per (business, from, to): the current rate.
--     - exchange_rate_history is the audit trail — never edit or delete.
--     - Every INSERT or UPDATE on exchange_rate fires a trigger appending to history.
--     - To get current rate (fn_current_rate does this for every money row, EXCHANGE RATE RULE):
--         SELECT rate FROM exchange_rate
--         WHERE id_business=? AND id_currency_from=? AND id_currency_to=?
--       (single row, PK lookup, cannot go wrong)
--     - To get rate on a past date:
--         SELECT rate FROM exchange_rate_history
--         WHERE id_business=? AND id_currency_from=? AND id_currency_to=? AND changed_at <= ?
--         ORDER BY changed_at DESC LIMIT 1

CREATE TABLE public.exchange_rate_history (
  id               bigserial      NOT NULL,
  id_business      bigint         NOT NULL,
  id_currency_from bigint         NOT NULL,
  id_currency_to   bigint         NOT NULL,
  rate             numeric(30,15) NOT NULL,
  id_staff         bigint         NULL,
  changed_at       timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT exchange_rate_history_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT exchange_rate_history_from_fkey FOREIGN KEY (id_business, id_currency_from)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_history_to_fkey FOREIGN KEY (id_business, id_currency_to)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_history_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_history_rate_check CHECK (rate > 0),
  -- *_finite: a real number. NaN orders above every number, so it passes every "> 0" check (REQUEST VALIDATION RULE)
  CONSTRAINT exchange_rate_history_rate_finite CHECK (rate <> 'NaN'::numeric AND rate <> 'Infinity'::numeric AND rate <> '-Infinity'::numeric)
);

CREATE INDEX exchange_rate_history_lookup_idx
  ON public.exchange_rate_history (id_business, id_currency_from, id_currency_to, changed_at);
