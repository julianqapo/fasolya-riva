-- add_take_money:
-- -id
-- -id_business
-- -id_currency
-- -exchange_rate
-- -id_staff
-- -amount
-- -amount_in_base_currency
-- -id_reversed_transaction
-- -is_tip_payout
-- -note
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Cash put into the drawer (positive) or taken out (negative), always cash, e.g.
--                change money at opening, cash taken to the bank, tips handed to staff
--                (is_tip_payout). Append-only.
-- USED BY:       drawer page (record_add_take_money: 'cash_drawer'; cancel_add_take_money:
--                'cancel_cash_drawer'); drawer reports.
-- RELATIONSHIPS:
--   currency, staff (id_business, id_x); itself (id_reversed_transaction, one-to-one)
-- FIELDS:
--   id                       (bigint) row number
--   id_business              (bigint) the business
--   id_currency              (bigint) the cash's currency
--   exchange_rate            (numeric(30,15)) from fn_current_rate
--   id_staff                 (bigint) who put or took the money
--   amount                   (bigint) + put in, − taken out, never 0; the app sets the sign from
--                            the Put / Take button
--   amount_in_base_currency  (bigint) set by fill_base
--   id_reversed_transaction  (bigint) the row this one cancels
--   is_tip_payout            (boolean) a take-out of tip money for staff (TIP RULE)
--   note                     (text)
--   created_at               (timestamptz)
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_add_take_money_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_add_take_money_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_add_take_money_fill_base  BEFORE INSERT → triggers/fn_add_take_money_fill_base.sql
--   trg_add_take_money_reverse    BEFORE INSERT WHEN cancelling → triggers/fn_add_take_money_reverse.sql
--   trg_add_take_money_summary    AFTER INSERT → triggers/fn_business_summary_recompute.sql (D)
--   trg_add_take_money_immutable  BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     rpc/record_add_take_money.sql, rpc/cancel_add_take_money.sql
-- RULES:
--   CHECK amount <> 0; amount and base the same sign.
--   CHECK a tip payout takes money out (its cancellation puts it back).
--   UNIQUE (id_business, id_reversed_transaction). Append-only.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| add_take_money: (immutable ledger: rows are never edited or deleted, corrections are new rows):   (DEFINED IN sql/tables/add_take_money.sql)
--| -id
--| -id_business
--| -id_currency (FOREIGN KEY, NOT NULL. always set by the app to the payment currency, never NULL)
--| -exchange_rate (NUMERIC(30, 15), NOT NULL, > 0. Set by trg_add_take_money_fill_base from fn_current_rate; the app never sends it (EXCHANGE RATE RULE). On a cancellation row it is the original's rate, see REVERSAL RULE)
--| -id_staff (who put or took the money)
--| -amount (bigint, never 0. positive = money put into the drawer, negative = money taken out. The app sets the sign from the Put / Take button, the user always types a positive number)
--| -amount_in_base_currency (bigint, BASE currency, smallest unit. Filled by trg_<table>_fill_base, rounded (see ROUNDING RULE). The app never sends it.)
--| -id_reversed_transaction (nullable. if this row cancels a mistake, points to the original. Trigger fills id_currency, exchange_rate, id_staff and is_tip_payout from the original and sets amount = original.amount × -1, see REVERSAL RULE)
--| -is_tip_payout (boolean, NOT NULL, default false. true when this take-out is tip money handed to staff; it lowers business_summary.tips (TIP RULE). A cancellation row copies the original's.)
--| -note
--| -created_at
--|
--|
--|
--| CHECK (amount <> 0)
--| CHECK (is_tip_payout = false OR amount < 0 OR id_reversed_transaction IS NOT NULL)
--|   -- handing tips out takes money out; only its cancellation puts it back (TIP RULE).
--| UNIQUE (id_business, id_reversed_transaction)   -- a row can be cancelled only once
--| FOREIGN KEY (id_business, id_reversed_transaction) REFERENCES add_take_money(id_business, id)
--|   -- per business: every local server starts ids at 1, so a global UNIQUE would
--|   -- reject business B reversing its row 5 after business A reversed its row 5
--|   -- on the cloud, and B's sync would stop.
--|
--| UPDATE and DELETE are blocked by trg_add_take_money_immutable → fn_raise_immutable.
--| Corrections are new rows with id_reversed_transaction set.
--|
--| Trigger — fill base-currency amount (BEFORE INSERT):
--|
--|   trg_add_take_money_fill_base
--|     Fires: BEFORE INSERT ON add_take_money FOR EACH ROW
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
--| Drawer cash in currency C =
--|   SUM(add_take_money.amount WHERE id_currency = C)
--| + SUM(reservation_transaction.amount WHERE id_currency = C
--|       AND type IN ('payment','refund','debt_payment','tip') AND payment_method = 'cash')
--| - SUM(expenditure.amount WHERE id_currency = C AND payment_method = 'cash')
--| - SUM(invoice_transaction.amount WHERE id_currency = C
--|       AND type IN ('payment','refund') AND payment_method = 'cash')
--|   -- Cash rows only: card and transfer money never enters the drawer (PAYMENT METHOD RULE).
--|   -- Why supplier payments are here: paying a supplier in cash takes money out
--|   -- of the drawer. This formula must equal business_summary.balance for C.

CREATE TABLE public.add_take_money (
  id                      bigserial      NOT NULL,
  id_business             bigint         NOT NULL,
  id_currency             bigint         NOT NULL,
  exchange_rate           numeric(30,15) NOT NULL,
  id_staff                bigint         NOT NULL,
  amount                  bigint         NOT NULL,
  amount_in_base_currency bigint         NOT NULL,
  id_reversed_transaction bigint         NULL,
  is_tip_payout           boolean        NOT NULL DEFAULT false,
  note                    text           NULL,
  created_at              timestamptz    NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT add_take_money_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT add_take_money_reversed_key UNIQUE (id_business, id_reversed_transaction),
  CONSTRAINT add_take_money_currency_fkey FOREIGN KEY (id_business, id_currency)
    REFERENCES public.currency (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT add_take_money_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT add_take_money_reversed_fkey FOREIGN KEY (id_business, id_reversed_transaction)
    REFERENCES public.add_take_money (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT add_take_money_rate_check CHECK (exchange_rate > 0),
  CONSTRAINT add_take_money_amount_check CHECK (amount <> 0),
  CONSTRAINT add_take_money_base_sign_check CHECK (
    (amount >= 0 AND amount_in_base_currency >= 0) OR (amount < 0 AND amount_in_base_currency < 0)),
  CONSTRAINT add_take_money_tip_check CHECK (NOT is_tip_payout OR amount < 0 OR id_reversed_transaction IS NOT NULL)
);

CREATE INDEX add_take_money_created_idx ON public.add_take_money (id_business, created_at);
