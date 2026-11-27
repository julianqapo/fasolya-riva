# Expenses service (`shared/services/expenses.ts`)

What it is for: what the Expenses page needs from the database, as one interface (`ExpensesDb`).

- Reads: the kinds still in use, the latest expenses and cash moves (reversal rows left out, their originals marked
  cancelled: REVERSAL RULE), and the drawer per currency (business_summary: balance and tips).
- Writes, only through the database functions: `addType`/`updateType` (create_expenditure_type,
  update_expenditure_type), `addExpense` (record_expenditure: a named receiver, never a staff id the page was not given),
  `cancelExpense` (cancel_expenditure), `moveCash` (record_add_take_money: the sign from Put in / Take out, a tip payout
  flagged), `cancelCash` (cancel_add_take_money).
- `supabase/expenses.ts` (tested with a fake client), `mock/expenses.ts` (INSUFFICIENT_FUNDS, TIPS_EXCEEDED, a kind's name
  unique, a cancel once, a request key counted once; tested). Names and columns are checked against `sql/` by
  `supabase/contract.test.ts`.
