-- invoice_transaction:
-- -id
-- -id_business
-- -id_supplier
-- -id_invoice
-- -id_currency
-- -exchange_rate
-- -type
-- -payment_method
-- -amount
-- -amount_in_base_currency
-- -amount_in_invoice_currency
-- -id_staff
-- -id_reversed_transaction
-- -note
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Money between the business and a supplier on one invoice: we pay ('payment'),
--                the supplier gives money back ('refund'), or forgives the rest ('write_off').
--                Append-only: a mistake is undone by a cancellation row (REVERSAL RULE).
-- USED BY:       invoices page (record_invoice_payment: 'pay_suppliers'; cancel_invoice_transaction:
--                'cancel_supplier_payment'); drawer and supplier reports.
-- RELATIONSHIPS:
--   invoice(id_business, id) → invoice_transaction(id_business, id_invoice)
--   supplier, currency, staff (id_business, id_x)
--   invoice_transaction(id_business, id) → invoice_transaction(id_business, id_reversed_transaction)
--     (one-to-one: a row is cancelled once)
-- FIELDS:
--   id                          (bigint) row number
--   id_business                 (bigint) the business
--   id_supplier                 (bigint) the invoice's supplier
--   id_invoice                  (bigint) the invoice
--   id_currency                 (bigint) the money's currency (may differ from the invoice's)
--   exchange_rate               (numeric(30,15)) from fn_current_rate; a cancellation copies the original's
--   type                        (invoice_transaction_type: payment | refund | write_off)
--   payment_method              (payment_method: cash | card | transfer) NULL only for write_off
--   amount                      (bigint) in id_currency; payment and write_off > 0, refund < 0;
--                               a cancellation has the opposite sign
--   amount_in_base_currency     (bigint) set by its fill_base trigger, never by the app
--   amount_in_invoice_currency  (bigint) how much of the invoice it settles, set by fill_base
--   id_staff                    (bigint) who recorded it (a cancellation keeps the original's)
--   id_reversed_transaction     (bigint) the row this one cancels
--   note                        (text)
--   created_at                  (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_invoice_transaction_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_invoice_transaction_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_invoice_transaction_fill_base       BEFORE INSERT → triggers/fn_invoice_transaction_fill_base.sql
--   trg_invoice_transaction_reverse         BEFORE INSERT WHEN cancelling → triggers/fn_invoice_transaction_reverse.sql
--   trg_invoice_transaction_overpay         BEFORE INSERT → triggers/fn_invoice_transaction_overpay.sql
--                                           (after fill_base by name order)
--   trg_invoice_transaction_paid            AFTER INSERT → triggers/fn_invoice_recompute_amount_paid.sql
--   trg_invoice_transaction_summary         AFTER INSERT → triggers/fn_business_summary_recompute.sql (C)
--   trg_invoice_transaction_immutable       BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     rpc/record_invoice_payment.sql, rpc/cancel_invoice_transaction.sql
-- RULES:
--   The 4 CHECKs of the design notes: amount sign by type; amount and base the same sign; what
--     it settles the same sign or 0; a method exactly when money moves.
--   UNIQUE (id_business, id_reversed_transaction): a row is cancelled once.
--   Append-only (fn_raise_immutable). Never hard-deleted.

CREATE TABLE public.invoice_transaction (
  id                         bigserial      NOT NULL,
  id_business                bigint         NOT NULL,
  id_supplier                bigint         NOT NULL,
  id_invoice                 bigint         NOT NULL,
  id_currency                bigint         NOT NULL,
  exchange_rate              numeric(30,15) NOT NULL,
  type                       public.invoice_transaction_type NOT NULL,
  payment_method             public.payment_method NULL,
  amount                     bigint         NOT NULL,
  amount_in_base_currency    bigint         NOT NULL,
  amount_in_invoice_currency bigint         NOT NULL,
  id_staff                   bigint         NOT NULL,
  id_reversed_transaction    bigint         NULL,
  note                       text           NULL,
  created_at                 timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT invoice_transaction_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_transaction_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT invoice_transaction_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_supplier_fkey FOREIGN KEY (id_business, id_supplier)
    REFERENCES public.supplier (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.invoice_transaction (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_transaction_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT invoice_transaction_amount_sign_check CHECK (
    id_reversed_transaction IS NOT NULL
    OR (type = 'refund' AND amount < 0)
    OR (type <> 'refund' AND amount > 0)),
  CONSTRAINT invoice_transaction_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT invoice_transaction_settles_sign_check CHECK (
    amount_in_invoice_currency = 0 OR sign(amount_in_invoice_currency) = sign(amount)),
  CONSTRAINT invoice_transaction_method_check CHECK ((type = 'write_off') = (payment_method IS NULL))
);

CREATE INDEX invoice_transaction_invoice_idx ON public.invoice_transaction (id_business, id_invoice);
CREATE INDEX invoice_transaction_created_idx ON public.invoice_transaction (id_business, created_at);
