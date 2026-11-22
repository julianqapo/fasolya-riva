-- expenditure:
-- -id
-- -id_business
-- -id_expenditure_type
-- -id_currency
-- -exchange_rate
-- -amount
-- -amount_in_base_currency
-- -payment_method
-- -id_staff
-- -id_staff_receiver
-- -id_reversed_transaction
-- -recipient_name
-- -note
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Money the business spends that is not a supplier invoice: rent, electricity, a
--                plumber, a delivery fee. Append-only; a mistake is undone by a cancellation row.
--                Paying a supplier's invoice is never an expense (record_invoice_payment).
-- USED BY:       expenses page (record_expenditure: 'expenses'; cancel_expenditure: 'cancel_expense');
--                drawer and reports.
-- RELATIONSHIPS:
--   expenditure_type, currency, staff (id_business, id_x); itself (id_reversed_transaction, one-to-one)
-- FIELDS:
--   id                       (bigint) row number
--   id_business              (bigint) the business
--   id_expenditure_type      (bigint) what kind of expense
--   id_currency              (bigint) the money's currency
--   exchange_rate            (numeric(30,15)) from fn_current_rate
--   amount                   (bigint) > 0; a cancellation is negative
--   amount_in_base_currency  (bigint) set by fill_base
--   payment_method           (payment_method) how it was paid
--   id_staff                 (bigint) who recorded it
--   id_staff_receiver        (bigint) the employee who got the money, if any
--   id_reversed_transaction  (bigint) the row this one cancels
--   recipient_name           (varchar(200)) who got the money when it is not staff
--   note                     (text)
--   created_at               (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_expenditure_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_expenditure_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_expenditure_fill_base  BEFORE INSERT → triggers/fn_expenditure_fill_base.sql
--   trg_expenditure_reverse    BEFORE INSERT WHEN cancelling → triggers/fn_expenditure_reverse.sql
--   trg_expenditure_summary    AFTER INSERT → triggers/fn_business_summary_recompute.sql (E)
--   trg_expenditure_immutable  BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     rpc/record_expenditure.sql, rpc/cancel_expenditure.sql
-- RULES:
--   CHECK a normal expense > 0, a cancellation < 0; amount and base the same sign.
--   CHECK someone got the money (an employee or a name).
--   UNIQUE (id_business, id_reversed_transaction). Append-only.

CREATE TABLE public.expenditure (
  id                      bigserial      NOT NULL,
  id_business             bigint         NOT NULL,
  id_expenditure_type     bigint         NOT NULL,
  id_currency             bigint         NOT NULL,
  exchange_rate           numeric(30,15) NOT NULL,
  amount                  bigint         NOT NULL,
  amount_in_base_currency bigint         NOT NULL,
  payment_method          public.payment_method NOT NULL,
  id_staff                bigint         NOT NULL,
  id_staff_receiver       bigint         NULL,
  id_reversed_transaction bigint         NULL,
  recipient_name          varchar(200)   NULL,
  note                    text           NULL,
  created_at              timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT expenditure_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT expenditure_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT expenditure_type_fkey FOREIGN KEY (id_business, id_expenditure_type)
    REFERENCES public.expenditure_type (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_receiver_fkey FOREIGN KEY (id_business, id_staff_receiver)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.expenditure (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT expenditure_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT expenditure_amount_sign_check CHECK (
    (id_reversed_transaction IS NULL AND amount > 0) OR (id_reversed_transaction IS NOT NULL AND amount < 0)),
  CONSTRAINT expenditure_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT expenditure_recipient_check CHECK (id_staff_receiver IS NOT NULL OR recipient_name IS NOT NULL)
);

CREATE INDEX expenditure_created_idx ON public.expenditure (id_business, created_at);
