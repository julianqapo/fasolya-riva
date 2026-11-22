-- currency:
-- -id
-- -id_business
-- -code
-- -symbol
-- -decimal_places
-- -is_base
-- -is_active
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The currencies one business uses. Each business owns its own rows (two businesses
--                can both have IQD). Exactly one is the base currency, chosen at sign-up: every
--                price, total, cost and report is counted in it. Its code and decimals can be
--                corrected until the first money row uses it (BASE CURRENCY CHANGE RULE).
-- USED BY:       sign-up (register_business, the base currency); the currency settings page
--                (add_currency, update_currency, delete_currency); every money row and its
--                fill_base trigger; fn_current_rate.
-- RELATIONSHIPS:
--   business(id) → currency(id_business)   (one-to-many)
--   currency(id_business, id) → exchange_rate(id_business, id_currency_from / id_currency_to),
--     business_summary, business_supplier_summary, monthly_business_summary_snapshot, invoice,
--     reservation_transaction, invoice_transaction, expenditure, add_take_money (id_currency)
--     (one-to-many)
-- FIELDS:
--   id              (bigint) row number
--   id_business     (bigint) the business
--   code            (varchar(3)) ISO code, e.g. 'IQD', 'USD'
--   symbol          (varchar(10)) shown next to amounts, e.g. 'IQD', '$'
--   decimal_places  (integer) 0–4: how many decimals the smallest unit has (IQD 0, USD 2, KWD 3);
--                   every amount in this currency is stored as a whole number of that unit
--   is_base         (boolean) true only on the base currency
--   is_active       (boolean) false = no longer offered on payment screens; old rows keep it
--   created_at      (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue            AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_currency_mirror_guard      BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (cloud copy
--                             of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_currency_block_on_lockdown BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_currency_create_summaries      AFTER INSERT → triggers/fn_currency_create_summaries.sql
--   trg_currency_lock_base             BEFORE UPDATE OF is_base → triggers/fn_currency_lock_base.sql
--   trg_currency_lock_fields           BEFORE UPDATE (code / decimals change) → triggers/fn_currency_lock_fields.sql
--   trg_currency_base_only_at_signup   BEFORE INSERT WHEN is_base → triggers/fn_currency_base_only_at_signup.sql
--   trg_currency_guard_delete          BEFORE DELETE → triggers/fn_currency_guard_delete.sql
-- FUNCTIONS:     rpc/register_business.sql, rpc/add_currency.sql, rpc/update_currency.sql,
--                rpc/delete_currency.sql (owner only); fn_current_rate and every fill_base trigger read it.
-- RULES:
--   UNIQUE (id_business, code): one IQD per business.
--   UNIQUE (id_business) WHERE is_base: at most one base. Exactly one, because register_business
--     saves it and it can never be deleted or stop being the base (the triggers above).
--   CHECK decimal_places 0–4. Why: amounts are stored in the smallest unit; IQD saved with 9
--     decimals would show a 15,000 burger as 0.000015.
--   CHECK code is 3 capital letters.
--   May be hard-deleted only when it is not the base, all its summaries are 0 and no money row
--     uses it (SOFT-DELETE RULE); its business_summary and business_supplier_summary rows go with
--     it (ON DELETE CASCADE on their side).
--   FK to business ON DELETE RESTRICT: a business is never deleted.

CREATE TABLE public.currency (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  code           varchar(3)  NOT NULL,
  symbol         varchar(10) NOT NULL,
  decimal_places integer     NOT NULL,
  is_base        boolean     NOT NULL DEFAULT false,
  is_active      boolean     NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT currency_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT currency_code_key UNIQUE (id_business, code),
  CONSTRAINT currency_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT currency_decimal_places_check CHECK (decimal_places BETWEEN 0 AND 4),
  CONSTRAINT currency_code_format_check CHECK (code ~ '^[A-Z]{3}$')
);

CREATE UNIQUE INDEX currency_one_base_idx ON public.currency (id_business) WHERE is_base;
