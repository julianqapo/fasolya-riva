# Expenses (`apps/staff/app/(shared)/expenses/`)

What it is for: money the business spends that is not a supplier invoice (rent, electricity, a plumber), its kinds, and
the cash drawer: the cash per currency, how much of it is the staff's tips, and cash put in or taken out. Every business
type uses it.

- Who sees it: staff with `expenses` (expenses and kinds), `cancel_expense`, `cash_drawer`, `cancel_cash_drawer`; the
  database checks each (NO_PERMISSION).
- Data: `shared/services/expenses.ts` (`load`, `addType`, `updateType`, `addExpense`, `cancelExpense`, `moveCash`,
  `cancelCash`): reads `expenditure_type`, `expenditure`, `business_summary` (balance, tips), `add_take_money`,
  `currency`; writes only through create_expenditure_type, update_expenditure_type, record_expenditure,
  cancel_expenditure, record_add_take_money, cancel_add_take_money.

## What staff see and do
- **Header band:** All and each kind of expense as tiles with their counts; a tile shows only that kind.
- **Expenses:** newest first, each with its kind, who got it, how it was paid, when, a note; a cancelled one stays, struck
  through; tapping one opens Cancel. **Kinds** and **Add expense** under them.
- **Cash drawer:** the cash in the drawer per currency, and how much of it is tips; the cash put in, taken out or handed
  out as tips (tap to cancel); **Cash in or out**.
- **Windows** (ADD AND CHANGE IN A WINDOW): an expense (kind, paid to, a note, paid by, the number pad with the currency
  beside the amount); the kinds (add, rename, remove: old expenses keep theirs); cash in or out (put in, taken out, tips
  handed out; what is in the drawer now; the pad); cancel (a reason; the cash comes back to the drawer).
- Every add carries a request key; a double tap or "Try again" saves it once. The drawer never goes below zero and tips
  handed out never above the tips (the database refuses: INSUFFICIENT_FUNDS, TIPS_EXCEEDED).

## Each device
Large screen and tablet: expenses beside the drawer (3 : 2), each scrolling inside itself and folding to a strip. Phone:
expenses over the drawer; Kinds, Cash and Expense in one row under the thumb; every sheet measured at 390×844 with no
scroll (labels the pills already say are kept for screen readers only).

## Answers
INVALID_VALUE, NOT_FOUND, NEGATIVE_VALUE, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, RATE_MISSING, ALREADY_CANCELLED,
ALREADY_A_REVERSAL, and the page's own AMOUNT_REQUIRED, NAME_REQUIRED, KIND_REQUIRED, RECEIVER_REQUIRED, plus the shared
ones; anything else UNKNOWN.

## Known limits
The receiver is a name; picking a staff member as the receiver (p_id_staff_receiver) waits for the Staff page. Dates show
in the device's time zone.
