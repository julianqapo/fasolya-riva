-- invoice:
-- -id
-- -id_business
-- -id_supplier
-- -id_currency
-- -exchange_rate
-- -inv_num
-- -total
-- -total_base
-- -final_total
-- -final_total_base
-- -amount_paid
-- -amount_paid_base
-- -is_paid
-- -created_at
-- -due_date
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A supplier invoice: the goods received on it (its batches, product_finish), its
--                discount, and what was paid on it. A debt in its own currency (INVOICE
--                SETTLEMENT RULE). Every total is a cache kept by triggers.
-- USED BY:       invoices page (create_invoice: 'receive_stock'; record_invoice_payment:
--                'pay_suppliers'); receive_stock; reports.
-- RELATIONSHIPS:
--   supplier(id_business, id) → invoice(id_business, id_supplier)   (many-to-one)
--   currency(id_business, id) → invoice(id_business, id_currency)   (many-to-one)
--   invoice(id_business, id) → product_finish, invoice_discount (one-to-one), invoice_transaction
--     (id_business, id_invoice)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                (bigint) row number
--   id_business       (bigint) the business
--   id_supplier       (bigint) the supplier; never changes
--   -id_currency (FOREIGN KEY, NOT NULL. references currency(id_business, id).
--                 The invoice is issued in exactly one currency. Never NULL.
--                 Native currency for total / final_total / amount_paid.)
--     Type: bigint.
--     Never changes after saving (INVOICE_LOCKED).
--   -exchange_rate (NUMERIC(30, 15), NOT NULL, > 0. Rate at invoice creation.
--                   base major units per 1 invoice major unit. Set by create_invoice
--                   from fn_current_rate; the app never sends it (EXCHANGE RATE RULE).
--                   Locked at insert time, never changes (trg_invoice_lock_fields). Used only to derive
--                   the _base fields below.)
--   -inv_num (invoice number starting from 1 for each id_business. Set ONLY by fn_invoice_assign_number,
--            INVOICE NUMBER RULE; the app never sends it.)
--     Type: bigint.
--   -total        (numeric(19,3) cache, INVOICE currency, NOT NULL, default 0. written ONLY by fn_invoice_apply_stock:
--                  + product_finish.total_cost (what the supplier charged for the batch, BATCH TOTAL
--                  RULE) when a batch of this invoice is saved, − the same when that batch is deleted,
--                  and − the change in ROUND(net returned × product_finish.total_cost / quantity) for
--                  each 'returned_to_supplier' movement on one of its batches. The net is every return
--                  of that batch so far; a cancelled return has a negative quantity, so the net falls
--                  and the invoice goes back up. Several returns add up to the same as one, and
--                  returning the whole batch takes off exactly total_cost. So the invoice matches the
--                  supplier's paper.
--                  (Replaced: + ROUND(quantity * cost), from a rounded cost of one, so
--                  "3 for 10,000" made 9,999.)
--                  truth = each batch's total_cost minus ROUND(net returned × total_cost ÷ quantity, 3);
--                  an empty invoice is 0. App never writes it.)
--   -total_base   (numeric(19,3) cache, BASE currency, NOT NULL, default 0. written ONLY by
--                  fn_invoice_apply_stock. A batch adds ROUND(quantity × cost_base, 3); a return subtracts
--                  ROUND(that movement's quantity × cost_base, 3). Not the one rounding used for total.
--                  The STOCK COST of the invoice's goods in base currency: each batch's
--                  cost per unit was converted and rounded (cost_base), and that is what
--                  profit uses (reservation_order.price_buy). It is NOT what is owed: per-unit
--                  rounding makes it differ from the invoice's own value, and the gap grows
--                  with cheap items in large quantities. Example: 3 screws for $1, rate 1,310: one
--                  screw is 436.667 IQD (rounded to 3 decimals), so total_base is 1,310.001, while the
--                  invoice ($1) is worth 1,310 (final_total_base).
--                  (Replaced: this field was called "the actual value used for accounting"
--                  and the one-step conversion "MUST NOT be used", while final_total_base,
--                  which is the one-step conversion, decides what is owed.))
--   -final_total  (numeric(19,3) cache, INVOICE currency, NOT NULL, default 0. written ONLY by fn_invoice_recompute_final_total.
--                  truth = discount_applied(total, invoice_discount). App never writes it.)
--   -final_total_base (numeric(19,3) cache, BASE currency, NOT NULL, default 0. written ONLY by
--                  fn_invoice_recompute_final_total.
--                  truth = fn_to_base(final_total, exchange_rate)
--                          (MONEY MATH RULE).
--                  What the invoice is worth in base currency at its own rate: the value
--                  used for what is owed (total_due_base, amount_paid_base) and reports.
--                  Stock cost is total_base, above.
--                  App never writes it.)
--   -amount_paid  (numeric(19,3) cache, INVOICE currency, NOT NULL, default 0. SOURCE OF TRUTH for is_paid.
--                  written ONLY by fn_invoice_recompute_amount_paid.
--                  truth = SUM(invoice_transaction.amount_in_invoice_currency)
--                          WHERE id_invoice = this AND type IN ('payment','refund','write_off'):
--                          what the payments have settled, in the invoice's own currency
--                          (INVOICE SETTLEMENT RULE). App never writes it.)
--   -amount_paid_base (numeric(19,3) cache, BASE currency, NOT NULL, default 0. written ONLY by fn_invoice_recompute_amount_paid.
--                  truth = fn_to_base(amount_paid, exchange_rate)
--                          (MONEY MATH RULE): what has been settled, valued at the invoice's own
--                          rate, like final_total_base. Used for total_due_base. App never writes it.)
--     Why NOT NULL, default 0 on these six: a new invoice has no batch yet, and a check that
--     compares with an empty value gets no answer and lets the action through. Example:
--     invoice #12 is created empty; with invoice.final_total empty, a 500,000 IQD supplier
--     payment (invoice_transaction.amount 500,000) skipped the overpay check, and the supplier
--     summary (business_supplier_summary.total_due) left that payment out, because
--     final_total − amount_paid was empty. (Replaced: no default, and the total added up the
--     batches with a SUM that was empty, not 0, for an invoice with no batch.)
--   -is_paid      (derived cache. written ONLY by fn_invoice_set_is_paid, the invoice row's
--                  own trigger (PAID FLAG RULE).
--                  truth = (amount_paid >= final_total), both in the invoice's currency, so a
--                  rate change can never change it (INVOICE SETTLEMENT RULE). App never writes it.)
--     (Replaced: an older version compared amount_paid_base with final_total_base, two base
--     values made at different rates; once the rate moved, a dollar invoice could never be
--     marked paid.)
--     Type: boolean.
--   created_at        (timestamptz)
--   -due_date     (date, nullable. The day the supplier wants to be paid by, as written on their paper; empty = no day
--                  given. Set when the invoice is opened (create_invoice) and changed later (set_invoice_due_date); the
--                  app sends only the day the person picked (MINIMUM INPUT RULE: only they know it). An invoice not paid
--                  (is_paid false) whose due_date is before the business's today (fn_business_today) is overdue
--                  (list_supplier_invoices). Why (owner, 2026-12-14): an owner with ten open invoices must see at a glance
--                  which ones are late. Example: Al-Noor's invoice 214 for 180,000 was due on 1 December; on 14 December it
--                  shows red, "Overdue 13 days", while invoice 219, due on 20 December, stays plain.)
-- TRIGGERS:
--   trg_invoice_subscription  BEFORE INSERT, skips sync pushes → triggers/fn_require_subscription_row.sql (on the cloud, a new
--                 row only for a business with paid time left: SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0113)
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_invoice_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_invoice_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_invoice_assign_number        BEFORE INSERT → triggers/fn_invoice_assign_number.sql
--   trg_invoice_set_is_paid          BEFORE INSERT OR UPDATE → triggers/fn_invoice_set_is_paid.sql
--   trg_invoice_lock_fields          BEFORE UPDATE (supplier, currency, rate, number) → triggers/fn_invoice_lock_fields.sql
--   trg_invoice_recompute_final_total AFTER UPDATE WHEN total changes → triggers/fn_invoice_recompute_final_total.sql (A)
--   trg_invoice_supplier_summary     AFTER UPDATE WHEN final_total or amount_paid change → triggers/fn_supplier_summary_recompute.sql
--   trg_invoice_paid_above_total     BEFORE UPDATE WHEN final_total goes down below amount_paid, skips sync pushes
--                                    → triggers/fn_invoice_paid_above_total.sql (OVERPAY, 0254)
--   trg_invoice_supplier_removed_insert BEFORE INSERT, skips sync pushes → triggers/fn_invoice_supplier_removed.sql
--   trg_invoice_supplier_removed     BEFORE UPDATE WHEN final_total, amount_paid or due_date change, skips sync pushes
--                                    → triggers/fn_invoice_supplier_removed.sql (SUPPLIER_REMOVED, 0259)
-- FUNCTIONS:     rpc/create_invoice.sql, rpc/set_invoice_due_date.sql, rpc/list_supplier_invoices.sql (read),
--                rpc/record_invoice_payment.sql, rpc/receive_stock.sql,
--                rpc/fn_reconcile_fix.sql (nightly recount, run_daily_jobs)
-- RULES:
--   CHECK exchange_rate a real number (not NaN or ±Infinity). Why: NaN orders above every number, so it passes
--     every "> 0" check. Example: damage of NaN cans made the stock NaN, and then 50,000 cans sold from 10 (0039).
--   Supplier, currency, rate and number never change (INVOICE_LOCKED).
--   CHECK due_date empty or from 2000-01-01 to 2199-12-31 (invoice_due_date_range, 0322; NOT VALID, though no older row has
--     one). Why: a slip of the keyboard (the year 0202 or 20260) would put the invoice years late or never late, and
--     the overdue list would lie. Example: 1 Dec 0202 typed for 1 Dec 2026 made a paid-on-time invoice "Overdue 1,824 years".
--   Never hard-deleted (SOFT-DELETE RULE).
--   Its total never goes down below what is paid on it (OVERPAY; sql/RULES.md: INVOICE PAID ABOVE TOTAL RULE, 0254):
--     a delete, return, correction or discount waits for the supplier's refund. Why: a deleted paid batch left
--     Abu Ali's invoice at 0 owed and 100,000 paid, so the same crates entered again could be paid twice.
--   A removed supplier's invoices never change again, and none is opened for them (SUPPLIER_REMOVED; sql/RULES.md:
--     REMOVED SUPPLIER RULE, 0259). Why: a refund on a removed supplier's paid invoice would make money owed where no
--     screen shows it.
--   No currency-match constraint on invoice_transaction.
--     The invoice currency and the payment currency are independent.
--     A USD invoice can be paid with IQD cash; a base-IQD invoice can be paid
--     with USD cash. How much of the invoice a payment settles: INVOICE SETTLEMENT RULE, next.
--
--   PRIMARY KEY (id_business, id)
--   UNIQUE (id_business, inv_num)   -- belt-and-suspenders: DB rejects duplicates even if the app forgets
--
--   Trigger:
--
--     trg_invoice_lock_fields (BEFORE UPDATE ON Invoice)
--       Fires: WHEN (OLD.id_supplier   IS DISTINCT FROM NEW.id_supplier
--                    OR OLD.id_currency   IS DISTINCT FROM NEW.id_currency
--                    OR OLD.exchange_rate IS DISTINCT FROM NEW.exchange_rate
--                    OR OLD.inv_num       IS DISTINCT FROM NEW.inv_num)
--       RAISE EXCEPTION
--         'invoice %.%: supplier, currency, rate and number cannot change after it is saved',
--         NEW.id_business, NEW.id
--         USING ERRCODE = 'check_violation',
--               DETAIL  = json_build_object('code','INVOICE_LOCKED','table','invoice','id',NEW.id)::text;
--       Why: the base totals are converted with the saved rate and the supplier balances
--       are kept per supplier and currency, and nothing recalculates them for these
--       changes. Example: moving a 500,000 IQD invoice to another supplier would leave the
--       first supplier still owed 500,000 and the second owed nothing. A wrong invoice is
--       left empty (its batches deleted while nothing was taken from them, its payments
--       cancelled) and entered again.
--
--   Triggers (three triggers, one function):
--
--     fn_invoice_apply_stock
--     Adds or subtracts one row's amount on the invoice, the same way as the bill
--     (fn_reservation_apply_line). Only four events change an invoice's goods:
--
--     Trigger A — two triggers, the same function (TRIGGER CONDITION RULE):
--                 AFTER INSERT ON product_finish WHEN (NEW.id_invoice IS NOT NULL), and
--                 AFTER DELETE ON product_finish WHEN (OLD.id_invoice IS NOT NULL)
--       A batch of this invoice is saved (+) or deleted (−; only a batch nothing was taken
--       from, trg_product_finish_block_delete). A batch's invoice never changes after saving,
--       and its quantity and total_cost change only through correct_batch (Trigger C); a sale only
--       changes item_left and never touches the invoice.
--         v_sign := +1 on INSERT, −1 on DELETE; the batch = NEW or OLD.
--         v_qty  := the batch's quantity
--
--     Trigger B — AFTER INSERT ON product_finish_movement
--                 WHEN (NEW.type = 'returned_to_supplier')
--       A return takes its value off the invoice of its batch (read FROM product_finish
--       WHERE id_business = NEW.id_business AND id = NEW.id_product_finish; a production batch
--       has no invoice, and record_return_to_supplier refuses it). The value is the change in
--       ROUND(net returned × total_cost ÷ quantity), the net including this movement. A cancelled
--       return has a negative quantity, so the net falls and that change adds value back.
--       Sales, damage, write-offs do NOT fire this — the supplier was paid
--       for the whole batch at purchase, we still owe for what we sold/broke.
--       Movements are append-only (fn_raise_immutable), so INSERT is the only event.
--         v_sign := −1; v_qty := NEW.quantity
--
--     Trigger C — AFTER UPDATE ON product_finish
--                 WHEN (NEW.id_invoice IS NOT NULL
--                       AND (OLD.quantity IS DISTINCT FROM NEW.quantity
--                            OR OLD.total_cost IS DISTINCT FROM NEW.total_cost
--                            OR OLD.cost_base IS DISTINCT FROM NEW.cost_base))   (only correct_batch)
--       Redoes the batch and the net of its returns at the new values, the same way Triggers A
--       and B left them:
--         the batch:        − OLD.total_cost + NEW.total_cost
--         the returns (type 'returned_to_supplier', reversals included, one net quantity):
--                           + ROUND(net × OLD.total_cost ÷ OLD.quantity)
--                           − ROUND(net × NEW.total_cost ÷ NEW.quantity)
--         (total_base still each movement's ROUND(quantity × cost_base)), then the function
--         body's LOCK and UPDATE with that difference.
--       Why one rounding of the net: the invoice holds that figure, and the nightly recount
--       counts it the same way, so it never finds a 1-unit difference to "correct".
--       Example: 100 cans for 750,000 saved (+750,000), none returned; corrected to 10 for
--       7,500: −750,000 + 7,500 = invoice.total 7,500.
--
--     Function body (both triggers), every statement filtered by id_business (BUSINESS ISOLATION RULE):
--       LOCK Invoice row FOR UPDATE (WHERE id_business = the row's id_business AND id = the batch's id_invoice).
--       UPDATE Invoice
--          SET total      = total      + the change in ROUND(net returned × total_cost / quantity),
--              total_base = total_base + v_sign * ROUND(v_qty * batch.cost_base)                    -- BASE currency
--       (for a whole batch, total gets exactly batch.total_cost, BATCH TOTAL RULE)
--        WHERE id_business = the row's id_business AND id = the batch's id_invoice;
--       Why one rounding of the net: quantities are decimals (2.5 kg of a 12.5 kg batch) and money
--       is a whole number. Rounding each return on its own does not add up to the paper total.
--       Example: 100 napkins bought for 50, returned one at a time: each ROUND(0.5) is 1, so the
--       invoice went to −50 and the supplier appeared to owe 50. ROUND(net × 50 ÷ 100) is 50 when
--       all 100 are back, and the invoice is 0. ROUND is half away from zero.
--       Why add and subtract: an invoice with no batch stays at 0 instead of an empty value.
--       Example: invoice #12 gets a batch of 10 kg chickpeas for 30,000 (+30,000); the batch was
--       typed on the wrong invoice and is deleted before anything was taken (−30,000): total 0.
--       (Replaced: the trigger added up every batch and return of the invoice on each change,
--       and with no batch left the first SUM was empty, not 0.)
--
--       fires fn_invoice_recompute_final_total (WHEN total changed)

CREATE TABLE public.invoice (
  id               bigserial      NOT NULL,
  id_business      bigint         NOT NULL,
  id_supplier      bigint         NOT NULL,
  id_currency      bigint         NOT NULL,
  exchange_rate    numeric(30,15) NOT NULL,
  inv_num          bigint         NOT NULL,
  total            numeric(19,3)         NOT NULL DEFAULT 0,
  total_base       numeric(19,3)         NOT NULL DEFAULT 0,
  final_total      numeric(19,3)         NOT NULL DEFAULT 0,
  final_total_base numeric(19,3)         NOT NULL DEFAULT 0,
  amount_paid      numeric(19,3)         NOT NULL DEFAULT 0,
  amount_paid_base numeric(19,3)         NOT NULL DEFAULT 0,
  is_paid          boolean        NOT NULL DEFAULT true,
  created_at       timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  due_date         date           NULL,
  CONSTRAINT invoice_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT invoice_number_key UNIQUE (id_business, inv_num),
  CONSTRAINT invoice_supplier_fkey FOREIGN KEY (id_business, id_supplier)
    REFERENCES public.supplier (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT invoice_rate_check CHECK (exchange_rate > 0),
  -- *_finite: a real number. NaN orders above every number, so it passes every "> 0" check (REQUEST VALIDATION RULE)
  CONSTRAINT invoice_exchange_rate_finite CHECK (exchange_rate <> 'NaN'::numeric AND exchange_rate <> 'Infinity'::numeric AND exchange_rate <> '-Infinity'::numeric),
  -- a day a person could mean: a mistyped year never makes an invoice decades late (0322)
  CONSTRAINT invoice_due_date_range CHECK (due_date IS NULL OR due_date BETWEEN DATE '2000-01-01' AND DATE '2199-12-31') NOT VALID
);

CREATE INDEX invoice_supplier_idx ON public.invoice (id_business, id_supplier, id_currency);
