-- log:
-- -id
-- -id_business
-- -table_name
-- -record_id
-- -action
-- -details
-- -id_staff
-- -id_customer
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The change history the owner sees: who changed what and when, for every money,
--                stock, permission and settings action. Every staff function writes one row; the
--                nightly check writes one for each correction (id_staff NULL = the system).
--                Append-only: nobody can edit or delete it. This is the audit log.
-- USED BY:       the change-history screens (read, staff of the business); every write function
--                (insert, through fn_log); the UNSENT CHANGES screen.
-- RELATIONSHIPS:
--   business(id) → log(id_business); staff(id_business, id) → log(id_business, id_staff)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   table_name   (varchar(60)) the table changed
--   record_id    (bigint) the id of the changed row
--   action       (log_action: insert | update | delete)
--   details      (jsonb) {field: {old_value, new_value}} on update, {field: value} on insert /
--                delete. Never a customer's phone or address (CUSTOMER ACCOUNT DELETION RULE)
--   id_staff     (bigint) the staff member who acted
--   id_customer  (uuid) the customer who acted; NO FOREIGN KEY
--   created_at   (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_log_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_log_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_log_immutable  BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     rpc/fn_log.sql (internal, the one writer used by every function)
-- RULES:
--   PRIMARY KEY (id_business, id), one normal table, no partitions (PARTITIONING RULE, decided
--     2026-11-22).
--   CHECK one actor at most; details never empty.
--   Append-only (fn_raise_immutable) and no DELETE privilege.
--   INDEX (id_business, table_name, record_id) for a row's history; (id_business, created_at) by date.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| Log:   (DEFINED IN sql/tables/log.sql)
--| -id
--| -id_business
--| -table_name
--| -record_id     (bigint. the primary key of the affected row)
--| -action        (ENUM: 'insert', 'update', 'delete')
--| -details       (jsonb. {field_name: {old_value, new_value}} on update;
--|                 {field_name: new_value} on insert;
--|                 {field_name: old_value} on delete)
--| -id_staff (nullable. the staff member who made this change)
--| -id_customer (uuid, nullable. Customer.id of the registered customer who made this change. NO FOREIGN KEY, see CUSTOMER ID RULE. Today no function sets it: customer functions write no Log row (RPC ONLY RULE, exception); it stays for a future customer action that changes a business table.)
--|   -- Nullable: most changes are made by staff or by the system, not by a customer.
--|   -- No foreign key on purpose: Customer exists only on the cloud, so a foreign key would make every local insert that fills it fail (CUSTOMER ID RULE).
--| -created_at
--|
--|
--| PRIMARY KEY (id_business, id)   -- the same key as every other business table (PARTITIONING RULE)
--|
--| CHECK (id_staff IS NULL OR id_customer IS NULL)   -- not both. If both are null, the system (trigger or cron job) made the change
--| CHECK (details IS NOT NULL)   -- all three actions require details, no need to enumerate
--|
--| UPDATE and DELETE are blocked by trg_log_immutable → fn_raise_immutable.
--| Corrections are new rows.
--|
--| INDEX (id_business, table_name, record_id)
--| INDEX (id_business, created_at)   -- for change-history screens by date (PARTITIONING RULE)

CREATE TABLE public.log (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  table_name  varchar(60) NOT NULL,
  record_id   bigint      NOT NULL,
  action      public.log_action NOT NULL,
  details     jsonb       NOT NULL,
  id_staff    bigint      NULL,
  id_customer uuid        NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT log_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT log_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT log_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT log_one_actor_check CHECK (id_staff IS NULL OR id_customer IS NULL)
);

CREATE INDEX log_record_idx ON public.log (id_business, table_name, record_id);
CREATE INDEX log_created_idx ON public.log (id_business, created_at);
