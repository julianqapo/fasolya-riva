# Expenses service (`shared/services/expenses.ts`)

What it is for: what the Expenses page needs from the database, as one interface (`ExpensesDb`).

- Reads: `page` (the Expenses table: list_expenses, 50 a page, sorted and counted by the database, TABLE READ RULE;
  reversal rows left out, their originals marked cancelled: REVERSAL RULE; this month's total not cancelled;
  `expensePage` gives the same pages for the pretend service); `load`: the kinds still in use, the latest cash moves
  (cancelled ones marked the same way), and the drawer per currency (business_summary: balance and tips).
- Writes, only through the database functions: `addType`/`updateType` (create_expenditure_type,
  update_expenditure_type), `addExpense` (record_expenditure: a named receiver, never a staff id the page was not given),
  `cancelExpense` (cancel_expenditure), `moveCash` (record_add_take_money: the sign from Put in / Take out, a tip payout
  flagged), `cancelCash` (cancel_add_take_money).
- `supabase/expenses.ts` (tested with a fake client), `mock/expenses.ts` (the table's pages, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, a kind's
  name unique, a cancel once, a request key counted once; tested). Names and columns are checked against `sql/` by
  `supabase/contract.test.ts`.
