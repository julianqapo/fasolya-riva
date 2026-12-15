-- supplier:
-- -id
-- -id_business
-- -name
-- -email
-- -is_active
-- -is_deleted
-- -deleted_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Who the business buys goods from. Invoices, payments and what is owed are kept
--                per supplier.
-- USED BY:       suppliers page (create_supplier, update_supplier: 'receive_stock'); invoices.
-- RELATIONSHIPS:
--   supplier(id_business, id) → invoice, invoice_transaction, business_supplier_summary
--     (id_business, id_supplier)   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   -id_business (even if they are retailers, they will create an account as business)
--     Type: bigint.
--   name         (varchar(200)) plain text, any language (decided 2026-11-22)
--   email        (varchar(320)) optional
--   is_active    (boolean)
--   -is_deleted (boolean, default false. soft-delete: preserves invoice history)
--   -deleted_at (timestamp, nullable. filled when is_deleted → true)
-- TRIGGERS:
--   trg_supplier_subscription  BEFORE INSERT, skips sync pushes → triggers/fn_require_subscription_row.sql (on the cloud, a new
--                 row only for a business with paid time left: SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0113)
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_supplier_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_supplier_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_supplier_create_business_supplier_summary  AFTER INSERT → triggers/fn_supplier_create_business_supplier_summary.sql
--   trg_supplier_removed_owes_nothing  BEFORE UPDATE WHEN is_deleted becomes true, skips sync pushes
--                               → triggers/fn_supplier_removed_owes_nothing.sql (SUPPLIER_OWED, SUPPLIER_OWES_US, 0259)
--   trg_supplier_removed_frozen  BEFORE UPDATE of a removed supplier, skips sync pushes
--                               → triggers/fn_supplier_removed_frozen.sql (SUPPLIER_REMOVED, 0351)
-- FUNCTIONS:     rpc/create_supplier.sql, rpc/update_supplier.sql
-- RULES:
--   Active suppliers' emails are unique per business ignoring capitals (LOOK-ALIKE NAME RULE): the table refuses it
--     with supplier_email_lower_key (0067, DATABASE IS THE GATE RULE); the functions check first (0057) so staff get
--     the friendly EMAIL_TAKEN.
--   CHECK deleted_at set exactly when is_deleted.
--   Removed only with no money open with them, in any currency (sql/RULES.md: REMOVED SUPPLIER RULE, 0259): SUPPLIER_OWED
--     while the business owes them, SUPPLIER_OWES_US while they owe it. Why: a removed supplier leaves the Suppliers list
--     and its "You owe" total, so the 400,000 still owed to Fresh Farms vanished from every screen.
--   PRIMARY KEY (id_business, id)
--   UNIQUE (id_business, email) WHERE is_deleted = false   -- no duplicate active suppliers with same email
--
--   Trigger:
--
--     trg_supplier_create_business_supplier_summary (AFTER INSERT)
--       INSERT INTO business_supplier_summary
--         (id_business, id_supplier, id_currency, total_due)
--       SELECT NEW.id_business, NEW.id, c.id, 0
--       FROM currency c
--       WHERE c.id_business = NEW.id_business
--       ON CONFLICT (id_business, id_supplier, id_currency) DO NOTHING
--
--       For every currency the business already defines, create a zero
--       summary row for the new supplier. If the business has no currencies
--       yet (impossible after registration, but possible if deleted), zero
--       rows are created — no error.
--
--       ON CONFLICT makes it idempotent. Soft-deleting a supplier does NOT
--       remove its summary rows: historical invoices still reference them,
--       and total_due will show whatever remains unpaid.

CREATE TABLE public.supplier (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  name        varchar(200) NOT NULL,
  email       varchar(320) NULL,
  is_active   boolean      NOT NULL DEFAULT true,
  is_deleted  boolean      NOT NULL DEFAULT false,
  deleted_at  timestamptz  NULL,
  CONSTRAINT supplier_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT supplier_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT supplier_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL))
);

-- LOOK-ALIKE NAME RULE in the table (0067)
CREATE UNIQUE INDEX supplier_email_lower_key ON public.supplier (id_business, pg_catalog.lower(email))
  WHERE NOT is_deleted AND email IS NOT NULL;
CREATE UNIQUE INDEX supplier_email_key ON public.supplier (id_business, email)
  WHERE NOT is_deleted AND email IS NOT NULL;
