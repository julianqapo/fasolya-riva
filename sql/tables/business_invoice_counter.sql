-- business_invoice_counter:
-- -id
-- -id_business
-- -counter
--
-- EXISTS ON:     both, synced
-- PURPOSE:       The last supplier-invoice number used by a business. Invoices are numbered 1, 2,
--                3 … per business, with no gaps, by one writer (INVOICE NUMBER RULE).
-- USED BY:       triggers/fn_invoice_assign_number.sql only (and the sign-up trigger that creates it).
-- RELATIONSHIPS: business(id) → business_invoice_counter(id_business)   (one-to-one)
-- FIELDS:
--   id           (bigint) always equal to id_business, so the row has the same key on both servers
--   id_business  (bigint) the business
--   counter      (bigint) the last number used; 0 before the first invoice
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_business_invoice_counter_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_business_invoice_counter_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     triggers/fn_business_create_invoice_counter.sql (creates it at sign-up),
--                triggers/fn_invoice_assign_number.sql (adds 1 in one statement)
-- RULES:
--   CHECK id = id_business. Why: a row created again after a manual restore gets the same key on
--     both servers, so a sync push updates the cloud's row instead of clashing on UNIQUE.
--   UNIQUE (id_business): one counter per business.
--   CHECK counter >= 0.
--   Never hard-deleted.

CREATE TABLE public.business_invoice_counter (
  id          bigint NOT NULL,
  id_business bigint NOT NULL,
  counter     bigint NOT NULL DEFAULT 0,
  CONSTRAINT business_invoice_counter_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_invoice_counter_business_key UNIQUE (id_business),
  CONSTRAINT business_invoice_counter_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_invoice_counter_same_id_check CHECK (id = id_business),
  CONSTRAINT business_invoice_counter_counter_check CHECK (counter >= 0)
);
