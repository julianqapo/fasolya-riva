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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| Expenditure:   (DEFINED IN sql/tables/expenditure.sql)
--| -id
--| -id_business
--| -id_expenditure_type
--| -id_currency (FOREIGN KEY, NOT NULL. always set by the app, never NULL)
--| -exchange_rate (NUMERIC(30, 15), NOT NULL, > 0. Set by trg_expenditure_fill_base from fn_current_rate; the app never sends it (EXCHANGE RATE RULE). On a cancellation row it is the original's rate, see REVERSAL RULE)
--| -amount (bigint, PAYMENT currency, smallest unit, never 0. Positive for an expense; negative only
--|          on a cancellation row. CHECK enforces this.)
--| -amount_in_base_currency (BASE currency, smallest unit. Filled by trg_<table>_fill_base, rounded (see ROUNDING RULE). The app never sends it.)
--| -payment_method (ENUM: 'cash', 'card', 'transfer', NOT NULL. Sent by the app; a cancellation row copies the original's, see PAYMENT METHOD RULE)
--| -id_staff (who recorded this expenditure)
--| -id_staff_receiver (nullable. fill it if the money went to an employee)
--| -id_reversed_transaction (nullable. if this row cancels a mistake, points to the original)
--| -recipient_name (for anyone who is not staff, e.g. a plumber, or a supplier paid for something
--|                  that is on no invoice, such as a delivery fee)
--|   -- No id_supplier here (closed decision): paying a supplier's invoice always goes through
--|   -- record_invoice_payment, the only path that lowers what is owed
--|   -- (business_supplier_summary.total_due). The expense screen says: "Paying a supplier for
--|   -- an invoice? Use Pay invoice."
--|   -- Why: an expense to a supplier takes the cash out of the drawer but leaves the invoice
--|   -- owed. Example: invoice #12 is 50,000 IQD; the cashier pays it as an expense, the invoice
--|   -- still shows 50,000 owed, and the owner pays it again a week later: 100,000 for a
--|   -- 50,000 invoice.
--|   -- (Replaced: an older version had id_supplier on expenses. It was removed before any
--|   -- database was built, so no migration removes a column.)
--| -note
--| -created_at
--|
--| PRIMARY KEY (id_business, id)
--|
--| UNIQUE (id_business, id_reversed_transaction)
--| FOREIGN KEY (id_business, id_reversed_transaction) REFERENCES Expenditure(id_business, id)
--|   -- per business: every local server starts ids at 1, so a global UNIQUE would
--|   -- reject business B reversing its row 5 after business A reversed its row 5
--|   -- on the cloud, and B's sync would stop.
--|
--|
--| CHECK (
--|   (id_reversed_transaction IS NULL     AND amount > 0)
--|   OR
--|   (id_reversed_transaction IS NOT NULL AND amount < 0)
--| )
--|   -- a normal expense is always positive; only its cancellation is negative (the reversal
--|   -- trigger sets it to the original amount × -1).
--|   -- Why: the drawer total subtracts expenses. An expense saved as -250,000 (copied from a
--|   -- bank app that shows payments as negative) would RAISE the drawer total by 250,000 while
--|   -- the real drawer lost 250,000, and the night count would be 500,000 short.
--|
--| CHECK (
--|   (amount >= 0 AND amount_in_base_currency >= 0)
--|   OR
--|   (amount <  0 AND amount_in_base_currency <  0)
--| )
--|   -- amount and amount_in_base_currency always carry the same sign, as on the other money
--|   -- ledgers.
--|
--| CHECK (id_staff_receiver IS NOT NULL OR recipient_name IS NOT NULL)
--|   -- every expense says who got the money: an employee, or a named person.
--|
--| UPDATE and DELETE are blocked by trg_expenditure_immutable → fn_raise_immutable.
--| Corrections are new rows with id_reversed_transaction set.
--|
--| Trigger — fill base-currency amount (BEFORE INSERT):
--|
--|   trg_expenditure_fill_base
--|     Fires: BEFORE INSERT ON Expenditure FOR EACH ROW
--|     PERFORM 1 FROM Business WHERE id = NEW.id_business FOR KEY SHARE;   -- BASE CURRENCY LOCK
--|     IF NEW.id_reversed_transaction IS NULL THEN
--|       NEW.exchange_rate := fn_current_rate(NEW.id_business, NEW.id_currency);   -- EXCHANGE RATE RULE
--|       SELECT ci.decimal_places, cb.decimal_places
--|         INTO v_pay_dec, v_base_dec
--|         FROM currency ci
--|         JOIN currency cb ON cb.id_business = ci.id_business AND cb.is_base = true
--|         WHERE ci.id_business = NEW.id_business AND ci.id = NEW.id_currency;
--|       NEW.amount_in_base_currency :=
--|         fn_to_base(NEW.amount, NEW.exchange_rate, v_pay_dec, v_base_dec);   -- MONEY MATH RULE
--|     END IF;
--|     -- The app never sends amount_in_base_currency; this trigger always sets it.
--|     -- The exact result often has decimals ($50.01 at 1310 = 65,513.1 IQD) and the
--|     -- column is a whole number, so it must be rounded. Calculating it here means
--|     -- the app and the database can never round differently.
--|     -- Reversal rows are skipped: the reversal trigger sets
--|     -- original.amount_in_base_currency × -1.
--|
--|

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
