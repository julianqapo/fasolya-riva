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
-- FIELDS:
--   id                (bigint) row number
--   id_business       (bigint) the business
--   id_currency_from  (bigint) the other currency
--   id_currency_to    (bigint) the base currency
--   rate              (numeric(30,15)) the rate that was set
--   id_staff          (bigint) who set it; NULL for a system change
--   changed_at        (timestamptz) when
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_exchange_rate_history_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_exchange_rate_history_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_exchange_rate_history_immutable  BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     triggers/fn_exchange_rate_history.sql (the only writer)
-- RULES:
--   Append-only: UPDATE and DELETE always raise (fn_raise_immutable).
--   CHECK rate > 0: the history never holds a rate the current rate cannot (decided 2026-11-22).
--   Rate on a date: the newest row with changed_at <= that date.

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
  CONSTRAINT exchange_rate_history_rate_check CHECK (rate > 0)
);

CREATE INDEX exchange_rate_history_lookup_idx
  ON public.exchange_rate_history (id_business, id_currency_from, id_currency_to, changed_at);
