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
--   The 4 CHECKs of the DESIGN NOTES below: amount sign by type; amount and base the same sign; what
--     it settles the same sign or 0; a method exactly when money moves.
--   UNIQUE (id_business, id_reversed_transaction): a row is cancelled once.
--   Append-only (fn_raise_immutable). Never hard-deleted.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| invoice_transaction: (immutable ledger: rows are never edited or deleted, corrections are new rows):   (DEFINED IN sql/tables/invoice_transaction.sql)
--| -id
--| -id_business
--| -id_supplier
--| -id_invoice
--| -id_currency (FOREIGN KEY, NOT NULL. The PAYMENT currency — may differ from the
--|               invoice currency. The app sets it explicitly on every insert.
--|               amount is in this currency; amount_in_base_currency is the
--|               base-currency equivalent using this row's exchange_rate.
--|               Same pattern as reservation_transaction. Never NULL.)
--| -exchange_rate (NUMERIC(30, 15), NOT NULL, > 0. Set by trg_invoice_transaction_fill_base from fn_current_rate; the app never sends it (EXCHANGE RATE RULE). On a cancellation row it is the original's rate, see REVERSAL RULE)
--| -type (ENUM: 'payment', 'refund', 'write_off')   (payment = we paid the supplier, refund = supplier gave money back, write_off = supplier forgave the remainder)
--| -payment_method (ENUM: 'cash', 'card', 'transfer'. Required for 'payment' and 'refund'; NULL for 'write_off'. Sent by the app; a cancellation row copies the original's, see PAYMENT METHOD RULE)
--| -amount (bigint, never 0. For normal rows: payment and write_off are positive, refund is negative. For cancellation rows: the opposite sign of the row it cancels. CHECK enforces this)
--| -amount_in_base_currency (bigint, converted amount in the tenant's base currency. Filled by trg_<table>_fill_base, rounded (see ROUNDING RULE). The app never sends it.)
--| -amount_in_invoice_currency (bigint, INVOICE currency, smallest unit. How much of the invoice this row settles (INVOICE SETTLEMENT RULE). Filled by trg_invoice_transaction_fill_base: the amount itself when the row's currency is the invoice's; otherwise converted at that day's rates. The app never sends it. On a cancellation row: the original's × -1, see REVERSAL RULE)
--| -id_staff (who recorded it)
--| -id_reversed_transaction (nullable. if this row cancels a mistake, it points to the row it cancels. A cancellation row must have the same type, the same id_supplier, the same id_invoice, and the amount x -1 of the original. A trigger fills these in automatically, the cashier only says "cancel row X")
--| -note
--| -created_at
--|
--|
--| Trigger on insert, when id_reversed_transaction is set:
--|
--| look up the original row
--| reject if the original is itself a cancellation row (id_reversed_transaction IS NOT NULL)
--| overwrite type, id_business, id_supplier, id_invoice, id_currency, exchange_rate, payment_method and id_staff with the original's values (REVERSAL RULE: the currency, method and staff member always come from the original, never from the app)
--| set amount                 = original.amount × -1
--| set amount_in_base_currency = original.amount_in_base_currency × -1
--| set amount_in_invoice_currency = original.amount_in_invoice_currency × -1
--|
--|
--| CHECK (
--|   id_reversed_transaction IS NOT NULL
--|   OR (type = 'refund' AND amount < 0)
--|   OR (type <> 'refund' AND amount > 0)
--| )
--|
--| CHECK (
--|   (amount >= 0 AND amount_in_base_currency >= 0)
--|   OR
--|   (amount <  0 AND amount_in_base_currency <  0)
--| )
--|   -- amount and amount_in_base_currency must carry the same sign.
--|   -- Reversal trigger must negate all three amounts.
--|
--| CHECK (amount_in_invoice_currency = 0 OR sign(amount_in_invoice_currency) = sign(amount))
--|   -- what a row settles has the same sign as the money that moved. It may round to 0: a few
--|   -- dinars toward a dollar invoice are worth less than one cent.
--|
--| CHECK ((type = 'write_off') = (payment_method IS NULL))
--|   -- only rows that move money carry a method (PAYMENT METHOD RULE).
--|
--| UNIQUE (id_business, id_reversed_transaction)   -- a row can be cancelled only once
--| FOREIGN KEY (id_business, id_reversed_transaction) REFERENCES invoice_transaction(id_business, id)
--|   -- per business: every local server starts ids at 1, so a global UNIQUE would
--|   -- reject business B reversing its row 5 after business A reversed its row 5
--|   -- on the cloud, and B's sync would stop.
--|
--| Trigger — fill base-currency amount (BEFORE INSERT):
--|
--|   trg_invoice_transaction_fill_base
--|     Fires: BEFORE INSERT ON invoice_transaction FOR EACH ROW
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
--|
--|       -- INVOICE SETTLEMENT RULE: how much of the invoice this row settles, in its currency.
--|       -- LOCK BEFORE READ: lock the invoice before reading what is left on it.
--|       SELECT i.id_currency, ci.decimal_places, i.final_total - i.amount_paid
--|         INTO v_inv_cur, v_inv_dec, v_left
--|         FROM Invoice i
--|         JOIN currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
--|        WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice
--|          FOR UPDATE OF i;
--|       IF NEW.id_currency = v_inv_cur THEN
--|         NEW.amount_in_invoice_currency := NEW.amount;
--|       ELSE
--|         v_inv_rate := fn_current_rate(NEW.id_business, v_inv_cur);   -- that day's rate, EXCHANGE RATE RULE
--|         NEW.amount_in_invoice_currency :=
--|           fn_from_base(NEW.amount_in_base_currency, v_inv_rate, v_base_dec, v_inv_dec);   -- MONEY MATH RULE
--|         -- Rounding cap for the payment that settles the invoice (same idea as the bill's cap).
--|         IF NEW.type = 'payment' AND NEW.amount_in_invoice_currency > v_left
--|            AND fn_from_base(fn_to_base(NEW.amount - 1, NEW.exchange_rate, v_pay_dec, v_base_dec),
--|                             v_inv_rate, v_base_dec, v_inv_dec) < v_left THEN
--|           NEW.amount_in_invoice_currency := v_left;
--|         END IF;
--|       END IF;
--|       -- Why the cap: one smallest unit of the payment's currency can be worth several units
--|       -- of the invoice's currency (1 US cent = 13.1 IQD at 1,310). An IQD invoice with 65,514
--|       -- left: $50.01 settles 65,513 (1 IQD left forever) and $50.02 settles 65,526 (refused as
--|       -- overpay). The smallest payment that covers what is left counts as exactly what is
--|       -- left; the drawer still gets the native $50.02.
--|     END IF;
--|     -- The app never sends amount_in_base_currency or amount_in_invoice_currency; this
--|     -- trigger always sets them.
--|     -- The exact result often has decimals ($50.01 at 1310 = 65,513.1 IQD) and the
--|     -- column is a whole number, so it must be rounded. Calculating it here means
--|     -- the app and the database can never round differently.
--|     -- Reversal rows are skipped: the reversal trigger sets both from the original × -1.
--|
--|
--| UPDATE and DELETE are blocked by trg_invoice_transaction_immutable → fn_raise_immutable.
--| Corrections are new rows with id_reversed_transaction set.
--|
--| Triggers:
--|
--|   fn_invoice_recompute_final_total
--|       A — AFTER UPDATE ON Invoice WHEN (NEW.total IS DISTINCT FROM OLD.total)
--|       B — AFTER INSERT OR UPDATE OR DELETE ON invoice_discount
--|     Body:
--|       Target: target_biz and target_invoice = the id_business and the invoice id of the row
--|               that fired (A: the Invoice row; B: the invoice_discount row, NEW or OLD).
--|       LOCK Invoice row FOR UPDATE (WHERE id_business = target_biz AND id = target_invoice).
--|       read Invoice.total
--|       read invoice_discount (type, value)
--|         WHERE id_business = target_biz AND id_invoice = target_invoice
--|
--|       v_final := discount_applied(total, discount)
--|       SELECT i.exchange_rate, ci.decimal_places, cb.decimal_places
--|         INTO v_rate, v_inv_dec, v_base_dec
--|         FROM Invoice i
--|         JOIN currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
--|         JOIN currency cb ON cb.id_business = i.id_business AND cb.is_base = true
--|         WHERE i.id_business = target_biz AND i.id = target_invoice;
--|       -- invoice smallest units → base smallest units
--|       v_final_base := fn_to_base(v_final, v_rate, v_inv_dec, v_base_dec);   -- MONEY MATH RULE
--|       UPDATE Invoice
--|          SET final_total      = v_final,
--|              final_total_base = v_final_base
--|         WHERE id_business = target_biz AND id = target_invoice
--|
--|
--|     -- fires fn_supplier_summary_recompute (WHEN final_total changed)
--|
--|   fn_invoice_recompute_amount_paid
--|     Fires: AFTER INSERT OR UPDATE OR DELETE ON invoice_transaction
--|     Body:
--|       Target: target_biz = COALESCE(NEW.id_business, OLD.id_business),
--|               target_invoice = COALESCE(NEW.id_invoice, OLD.id_invoice).
--|       LOCK Invoice row FOR UPDATE (WHERE id_business = target_biz AND id = target_invoice).
--|       read Invoice.exchange_rate, Invoice.id_currency
--|       SELECT ci.decimal_places, cb.decimal_places
--|         INTO v_inv_dec, v_base_dec
--|         FROM Invoice i
--|         JOIN currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
--|         JOIN currency cb ON cb.id_business = i.id_business AND cb.is_base = true
--|         WHERE i.id_business = target_biz AND i.id = target_invoice;
--|
--|       -- In the invoice's own currency (INVOICE SETTLEMENT RULE). Never SUM(amount): that
--|       -- would mix payment currencies.
--|       v_paid := COALESCE(SUM(amount_in_invoice_currency), 0) FROM invoice_transaction
--|                 WHERE id_business = target_biz AND id_invoice = target_invoice
--|                   AND type IN ('payment','refund','write_off')
--|
--|       -- Valued at the invoice's own rate, like final_total_base.
--|       v_paid_base := fn_to_base(v_paid, Invoice.exchange_rate, v_inv_dec, v_base_dec)   -- MONEY MATH RULE
--|
--|       UPDATE Invoice
--|          SET amount_paid      = v_paid,
--|              amount_paid_base = v_paid_base
--|         WHERE id_business = target_biz AND id = target_invoice
--|       -- This UPDATE fires fn_invoice_set_is_paid, which sets is_paid (PAID FLAG RULE), and
--|       -- fn_supplier_summary_recompute (amount_paid changed).
--|
--|     amount_paid is the source of truth for is_paid. The overpay trigger already rejects any
--|     payment that would push amount_paid above final_total.
--|
--|   fn_invoice_set_is_paid (THE one writer of Invoice.is_paid, PAID FLAG RULE)
--|     Fires: BEFORE INSERT OR UPDATE ON Invoice FOR EACH ROW
--|     NEW.is_paid := COALESCE(NEW.amount_paid, 0) >= COALESCE(NEW.final_total, 0);   -- invoice currency, INVOICE SETTLEMENT RULE
--|     RETURN NEW;
--|     -- Every change that can flip it reaches this row: a payment updates amount_paid
--|     -- (fn_invoice_recompute_amount_paid); a delivery, a return or a discount updates
--|     -- final_total (fn_invoice_recompute_final_total).
--|
--|
--|   fn_supplier_summary_recompute
--|     Fires: AFTER UPDATE ON Invoice
--|            WHEN (NEW.final_total IS DISTINCT FROM OLD.final_total
--|                  OR NEW.amount_paid IS DISTINCT FROM OLD.amount_paid)
--|     -- One trigger: a payment changes the invoice's amount_paid, so the summary only needs
--|     -- to watch the invoice. (Replaced: a second trigger on invoice_transaction recounted
--|     -- the payments itself.)
--|     Body:
--|       Target (id_business, id_supplier, id_currency) = NEW's: the invoice that changed. Its
--|       supplier and currency never change (trg_invoice_lock_fields).
--|       LOCK business_supplier_summary row FOR UPDATE (WHERE id_business = target_biz
--|         AND id_supplier = target_supplier AND id_currency = target_currency).
--|
--|       -- What is still owed, in the invoices' own currency (INVOICE SETTLEMENT RULE), and the
--|       -- same valued at each invoice's own rate.
--|       SELECT COALESCE(SUM(final_total - amount_paid), 0),
--|              COALESCE(SUM(final_total_base - amount_paid_base), 0)
--|         INTO v_due, v_due_base
--|         FROM Invoice
--|        WHERE id_business = target_biz
--|          AND id_supplier = target_supplier
--|          AND id_currency = target_currency;
--|
--|       UPDATE business_supplier_summary
--|          SET total_due      = v_due,
--|              total_due_base = v_due_base
--|         WHERE id_business = target_biz
--|           AND id_supplier = target_supplier
--|           AND id_currency = target_currency
--|
--|     -- fires fn_business_summary_recompute (WHEN total_due changed)
--|
--|
--|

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
