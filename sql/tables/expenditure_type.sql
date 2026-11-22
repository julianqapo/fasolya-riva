-- expenditure_type:
-- -id
-- -id_business
-- -name
-- -is_deleted
-- -deleted_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The business's own list of expense kinds (rent, electricity, cleaning).
-- USED BY:       expenses page (create_expenditure_type, update_expenditure_type: 'expenses').
-- RELATIONSHIPS:
--   expenditure_type(id_business, id) → expenditure(id_business, id_expenditure_type)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   name         (varchar(200)) plain text (decided 2026-11-22)
--   is_deleted   (boolean) true = removed; old expenses still point to it
--   deleted_at   (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_expenditure_type_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_expenditure_type_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/create_expenditure_type.sql, rpc/update_expenditure_type.sql
-- RULES:
--   UNIQUE (id_business, name) WHERE NOT is_deleted.
--   CHECK deleted_at set exactly when is_deleted. Never hard-deleted.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| expenditure_type:   (DEFINED IN sql/tables/expenditure_type.sql)
--| -id
--| -id_business
--| -name
--| -is_deleted (boolean, NOT NULL, default false. SOFT-DELETE RULE: old expenditures still point
--|             to a removed type.)
--| -deleted_at (timestamp, nullable. filled when is_deleted → true)
--|
--| PRIMARY KEY (id_business, id)
--|

CREATE TABLE public.expenditure_type (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  name        varchar(200) NOT NULL,
  is_deleted  boolean      NOT NULL DEFAULT false,
  deleted_at  timestamptz  NULL,
  CONSTRAINT expenditure_type_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT expenditure_type_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_type_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

CREATE UNIQUE INDEX expenditure_type_name_key ON public.expenditure_type (id_business, name) WHERE NOT is_deleted;
