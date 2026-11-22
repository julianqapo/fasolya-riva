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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| One per business. Increased ONLY by fn_invoice_assign_number (INVOICE NUMBER RULE below).
--| business_invoice_counter:   (DEFINED IN sql/tables/business_invoice_counter.sql)
--| -id          (bigint, NOT NULL. Always equal to id_business (CHECK below). Every synced table
--|               has an id column: the enqueue trigger stores it in sync_queue.record_id.)
--| -id_business (bigint, NOT NULL. FOREIGN KEY → Business(id). The business whose invoices this
--|               row numbers. One row per business.)
--| -counter (bigint, the last used invoice number)
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business)        -- one counter per business; fn_invoice_assign_number's ON CONFLICT uses it
--| CHECK (id = id_business)
--|   -- Why id equals the business id: the row is created on the cloud at registration and copied
--|   -- to the local server. If it ever had to be created again (a manual restore), it gets the
--|   -- same key on both servers, so the sync push updates the cloud's row instead of clashing
--|   -- with it on UNIQUE (id_business) and stopping the business's sync.
--|   -- Why id_business at all: every table that belongs to a business has one
--|   -- (BUSINESS ISOLATION RULE). With it, the enqueue trigger, the SYNC LOCK GUARD and the
--|   -- business check of apply_sync_batch treat this table like every other one, with no
--|   -- special case.
--|   -- (Replaced: an older version had only id = business.id, the one table without id_business.)
--|
--| Note: a row is created automatically by
--| trg_business_create_invoice_counter (AFTER INSERT ON Business) with
--| counter = 0, so the row always exists before the first invoice is
--| issued (BUSINESS REGISTRATION RULE).
--|
--|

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
