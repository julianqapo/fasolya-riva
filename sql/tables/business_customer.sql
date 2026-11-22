-- business_customer:
-- -id
-- -id_business
-- -name
-- -phone_number
-- -id_customer
-- -note
-- -debt
-- -is_active
-- -is_deleted
-- -deleted_at
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The business's own list of people it gives credit to: someone who takes a bill
--                as debt and pays later. Most have no app account (name and phone only); an app
--                customer is linked by id_customer, only from a bill they joined (DEBT FROM JOIN RULE).
-- USED BY:       customers page (find_or_create_business_customer, update_business_customer:
--                'manage_customers'); close_bill (debt), record_debt_payment, write_off_debt.
-- RELATIONSHIPS:
--   business_customer(id_business, id) → reservation_transaction(id_business, id_business_customer)
-- FIELDS:
--   id            (bigint) row number
--   id_business   (bigint) the business
--   name          (varchar(200)) as staff typed it
--   phone_number  (varchar(30)) optional
--   id_customer   (uuid) the app account, if any; NO FOREIGN KEY (CUSTOMER ID RULE)
--   note          (text)
--   debt          (bigint) base currency: what this person owes; written only by fn_business_customer_debt
--   is_active     (boolean) false = no new debt
--   is_deleted    (boolean) true = removed (only when the debt is 0, CUSTOMER_HAS_DEBT)
--   deleted_at    (timestamptz)
--   created_at    (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_business_customer_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_business_customer_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_business_customer_block_delete  BEFORE DELETE → triggers/fn_business_customer_block_delete.sql
-- FUNCTIONS:     rpc/find_or_create_business_customer.sql, rpc/update_business_customer.sql,
--                rpc/close_bill.sql, rpc/record_debt_payment.sql, rpc/write_off_debt.sql,
--                triggers/fn_business_customer_debt.sql
-- RULES:
--   CHECK debt >= 0: nobody owes less than nothing.
--   UNIQUE (id_business, id_customer) and (id_business, phone_number) WHERE NOT is_deleted: one
--     active row per person, so debts are not split over duplicates.
--   CHECK deleted_at set exactly when is_deleted; a removed person cannot be active.
--   Never hard-deleted (debt history points to it).

CREATE TABLE public.business_customer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  name         varchar(200) NOT NULL,
  phone_number varchar(30)  NULL,
  id_customer  uuid         NULL,
  note         text         NULL,
  debt         bigint       NOT NULL DEFAULT 0,
  is_active    boolean      NOT NULL DEFAULT true,
  is_deleted   boolean      NOT NULL DEFAULT false,
  deleted_at   timestamptz  NULL,
  created_at   timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_customer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_customer_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_customer_debt_check CHECK (debt >= 0),
  CONSTRAINT business_customer_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT business_customer_active_deleted_check CHECK (NOT (is_active AND is_deleted))
);

CREATE UNIQUE INDEX business_customer_customer_key ON public.business_customer (id_business, id_customer)
  WHERE NOT is_deleted AND id_customer IS NOT NULL;
CREATE UNIQUE INDEX business_customer_phone_key ON public.business_customer (id_business, phone_number)
  WHERE NOT is_deleted AND phone_number IS NOT NULL;
