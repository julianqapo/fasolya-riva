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
