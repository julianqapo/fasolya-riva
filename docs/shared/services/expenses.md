# Expenses service (`shared/services/expenses.ts`)

What it is for: what the Expenses page needs from the database, as one interface (`ExpensesDb`).

- Reads: `page` (the Expenses table: list_expenses, 50 a page, sorted and counted by the database, TABLE READ RULE;
  reversal rows left out, their originals marked cancelled: REVERSAL RULE; this month's total not cancelled); `load`: the kinds still in use, the latest cash moves
  (cancelled ones marked the same way), and the drawer per currency (business_summary: balance and tips). A cash move shows in its own currency, also one turned off later; a currency turned off has no drawer card (it holds nothing: CURRENCY_HAS_MONEY) and is not offered for new money.
- Writes, only through the database functions: `addType`/`updateType` (create_expenditure_type,
  update_expenditure_type), `addExpense` (record_expenditure: a named receiver, never a staff id the page was not given),
  `cancelExpense` (cancel_expenditure), `moveCash` (record_add_take_money: the sign from Put in / Take out, a tip payout
  flagged and given its payment method — cash, card or transfer, 0444; cash in/out is always cash), `cancelCash` (cancel_add_take_money).
- `supabase/expenses.ts`, tested on real rows in `supabase/expenses.int.test.ts`: Riva's owner puts a float in the
  drawer on the development database, pays a cash and a transfer expense, hands out tips, and cancels it all; every
  check is against the drawer's real balance (the table's pages, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, a kind's name used
  once, a cancel once, a request key counted once; NO DUMMY DATA RULE). Names and columns are checked against `sql/` by
  `supabase/contract.test.ts`.
