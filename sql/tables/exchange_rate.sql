-- exchange_rate:
-- -id
-- -id_business
-- -id_currency_from
-- -id_currency_to
-- -rate
-- -updated_at
-- -updated_by_staff
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The current rate of each of the business's other currencies to its base
--                currency, set by the owner. Money rows never take a rate from the app; they read
--                this one (EXCHANGE RATE RULE). One row per pair: a fast lookup with no sorting.
-- USED BY:       currency settings (set_exchange_rate, owner only); fn_current_rate (every money row).
-- RELATIONSHIPS:
--   currency(id_business, id) → exchange_rate(id_business, id_currency_from) and
--     (id_business, id_currency_to)   (one-to-many each)
--   staff(id_business, id) → exchange_rate(id_business, updated_by_staff)   (one-to-many)
-- FIELDS:
--   id                (bigint) row number
--   id_business       (bigint) the business
--   id_currency_from  (bigint) the other currency (e.g. USD)
--   id_currency_to    (bigint) always the base currency (set by set_exchange_rate)
--   rate              (numeric(30,15)) base major units for 1 major unit of the other currency,
--                     15 decimals (RATE PRECISION RULE)
--   updated_at        (timestamptz) when it was last set
--   updated_by_staff  (bigint) who set it
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_exchange_rate_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_exchange_rate_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_exchange_rate_history  AFTER INSERT OR UPDATE → triggers/fn_exchange_rate_history.sql
-- FUNCTIONS:     rpc/set_exchange_rate.sql (writes, FOR UPDATE), rpc/fn_current_rate.sql (reads FOR SHARE)
-- RULES:
--   UNIQUE (id_business, id_currency_from, id_currency_to): one current rate per pair.
--   CHECK rate > 0. Why: an empty or 0 rate makes the base amount 0, so the drawer would count a
--     payment the bill ignores.
--   CHECK from <> to.
--   Never hard-deleted (its history and money rows depend on it).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| exchange_rate (current rate, ONE row per pair — fast lookup, no sorting):   (DEFINED IN sql/tables/exchange_rate.sql)
--| -id
--| -id_business
--| -id_currency_from
--| -id_currency_to
--| -rate (NUMERIC(30, 15), CHECK (rate > 0). base major units per 1 payment major unit. Money
--|       rows use only the pairs whose id_currency_to is the base currency, through
--|       fn_current_rate (EXCHANGE RATE RULE).)
--| -updated_at
--| -updated_by_staff (nullable. who changed the rate)
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business, id_currency_from, id_currency_to)
--|   -- "one current rate per pair" is a UNIQUE constraint, not the PK.
--|   -- Same reasoning as product_price: sync_queue and fn_push_to_cloud
--|   -- address rows by (id_business, id), so the PK must be that, and the
--|   -- business uniqueness moves to a UNIQUE index.
--|

CREATE TABLE public.exchange_rate (
  id               bigserial      NOT NULL,
  id_business      bigint         NOT NULL,
  id_currency_from bigint         NOT NULL,
  id_currency_to   bigint         NOT NULL,
  rate             numeric(30,15) NOT NULL,
  updated_at       timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  updated_by_staff bigint         NULL,
  CONSTRAINT exchange_rate_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT exchange_rate_pair_key UNIQUE (id_business, id_currency_from, id_currency_to),
  CONSTRAINT exchange_rate_from_fkey FOREIGN KEY (id_business, id_currency_from)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_to_fkey FOREIGN KEY (id_business, id_currency_to)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_staff_fkey FOREIGN KEY (id_business, updated_by_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT exchange_rate_rate_check CHECK (rate > 0),
  CONSTRAINT exchange_rate_pair_check CHECK (id_currency_from <> id_currency_to)
);
