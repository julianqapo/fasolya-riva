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
--                customer is linked by id_customer, only from a debt request they confirmed (DEBT CONFIRMED FIRST
--                RULE, 0235: close_bill makes the row with their name and the phone they shared).
-- USED BY:       customers page (find_or_create_business_customer, update_business_customer:
--                'manage_customers'); close_bill (debt), record_debt_payment, write_off_debt.
-- RELATIONSHIPS:
--   business_customer(id_business, id) → reservation_transaction(id_business, id_business_customer)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id            (bigint) row number
--   id_business   (bigint) the business
--   name          (varchar(200)) as staff typed it, or for an app customer the account's name, copied
--                 when linked from a join; kept when the account is deleted (CUSTOMER ACCOUNT DELETION
--                 RULE point 4: the business must know who owes it)
--   -phone_number (nullable)
--     Type: varchar(30).
--   -id_customer (uuid, nullable. Customer.id, fill it only if this person has a registered account. NO FOREIGN KEY, see CUSTOMER ID RULE. A debt on a row with id_customer set is allowed only from a request that customer confirmed (DEBT CONFIRMED FIRST RULE).)
--     Nullable: most people who take debt have no app account; only name / phone are known.
--     No foreign key on purpose: Customer exists only on the cloud, so a foreign key would make every local insert that fills it fail (CUSTOMER ID RULE).
--   note          (text)
--   -debt (numeric(19,3) cache, BASE currency, NOT NULL, default 0, CHECK (debt >= 0). What this customer
--          owes in total. Written ONLY by fn_business_customer_debt (DEBT RULE); the app and the
--          functions never write it. The nightly recount (fn_reconcile_find / fn_reconcile_fix) recounts it.)
--   is_active     (boolean) false = no new debt
--   -is_deleted (boolean, NOT NULL, default false. Soft-delete per SOFT-DELETE RULE.
--               Kept as soft delete so debt history keeps pointing at the row.)
--     Only when the debt is 0 (CUSTOMER_HAS_DEBT).
--   -deleted_at (timestamp, nullable. Stamped when is_deleted → true.)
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
--   RLS: staff read it only with take_payment, manage_customers or corrections, the owner always (DEBT CUSTOMER
--     READ RULE, 0055). Why: names, phones and debts are personal.
--   UNIQUE (id_business, id_customer) and (id_business, phone_number) WHERE NOT is_deleted: one
--     active row per person, so debts are not split over duplicates.
--   UNIQUE (id_business, lower(btrim(name))) WHERE NOT is_deleted (CUSTOMER NAME RULE, 0233): two customers of one
--     business never share a name, capitals and spaces at the ends ignored; staff type the full name instead
--     (CUSTOMER_NAME_TAKEN). Why: with two "Omar", staff cannot tell whose debt is whose. A removed customer's name is free.
--   CHECK deleted_at set exactly when is_deleted; a removed person cannot be active.
--   # to solve the problem when it's a debt for non-registered customer.
--
--   PRIMARY KEY (id_business, id)
--   UNIQUE (id_business, id_customer)   WHERE is_deleted = false
--   UNIQUE (id_business, phone_number)  WHERE is_deleted = false
--     Partial on is_deleted = false so a customer who was soft-deleted can be
--     re-created with the same phone / id_customer if they return.
--
--   BEFORE DELETE trigger raises:
--     'business_customer %.% cannot be hard-deleted; set is_deleted = true instead'
--
--   Trigger — keep business_customer.debt (DEBT RULE):
--
--     fn_business_customer_debt
--       Fires: AFTER INSERT ON reservation_transaction FOR EACH ROW
--              WHEN (NEW.type IN ('debt', 'debt_payment', 'debt_write_off'))
--       INSERT only: the ledger is append-only. A cancellation row has the opposite sign of
--       its original, so its delta undoes it.
--       One statement: the UPDATE locks the customer row itself (LOCK BEFORE READ); the debt
--       overpay trigger already locked it for a payment.
--       UPDATE business_customer
--          SET debt = debt + CASE NEW.type WHEN 'debt' THEN NEW.amount_in_base_currency
--                                          ELSE - NEW.amount_in_base_currency END
--        WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
--       CHECK (debt >= 0) refuses anything that would make the customer owe less than 0.

CREATE TABLE public.business_customer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  name         varchar(200) NOT NULL,
  phone_number varchar(30)  NULL,
  id_customer  uuid         NULL,
  note         text         NULL,
  debt         numeric(19,3)       NOT NULL DEFAULT 0,
  is_active    boolean      NOT NULL DEFAULT true,
  is_deleted   boolean      NOT NULL DEFAULT false,
  deleted_at   timestamptz  NULL,
  created_at   timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_customer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_customer_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_customer_debt_check CHECK (debt >= 0),
  CONSTRAINT business_customer_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT business_customer_active_deleted_check CHECK (NOT (is_active AND is_deleted)),
  -- DATABASE IS THE GATE RULE (0068): a customer who still owes is never removed (CUSTOMER_HAS_DEBT in update_business_customer)
  CONSTRAINT business_customer_removed_no_debt_check CHECK (NOT is_deleted OR debt = 0)
);

CREATE UNIQUE INDEX business_customer_customer_key ON public.business_customer (id_business, id_customer)
  WHERE NOT is_deleted AND id_customer IS NOT NULL;
CREATE UNIQUE INDEX business_customer_phone_key ON public.business_customer (id_business, phone_number)
  WHERE NOT is_deleted AND phone_number IS NOT NULL;
-- CUSTOMER NAME RULE (0233): one active customer per name in a business, capitals and spaces at the ends ignored
CREATE UNIQUE INDEX business_customer_name_key ON public.business_customer (id_business, pg_catalog.lower(pg_catalog.btrim(name)))
  WHERE NOT is_deleted;
