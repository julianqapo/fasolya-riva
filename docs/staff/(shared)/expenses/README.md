# Expenses (`apps/staff/app/(shared)/expenses/`)

What it is for: money the business spends that is not a supplier invoice (rent, electricity, a plumber), its kinds, and
the cash drawer: the cash per currency, the staff's tips left to hand out (cash, card or transfer), and cash put in or taken out. Every business
type uses it.

- Who sees it: staff with `expenses` (expenses and kinds), `cancel_expense`, `cash_drawer`, `cancel_cash_drawer`, and
  `view_reports` (reads); the database checks each (NO_PERMISSION).
- Data: `shared/services/expenses.ts` (`page`: list_expenses, `load`, `addType`, `updateType`, `addExpense`, `cancelExpense`, `moveCash`,
  `cancelCash`): reads `expenditure_type`, `expenditure`, `business_summary` (balance, tips), `add_take_money`,
  `currency`; writes only through create_expenditure_type, update_expenditure_type, record_expenditure,
  cancel_expenditure, record_add_take_money, cancel_add_take_money.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** **Kinds** and **+ Expense** at its end (the phone: Kinds under the large title, after Expenses / Drawer; + Expense in the action bar at the bottom while Expenses is chosen, owner, 2026-12-06). A list it may not read says so once, with no Try again and no "0 of 0" under it. Why: a refusal for who the person is answers the same every time, and "0 of 0" reads as "no expenses".
- **Expenses:** the shared Table (large screen: Date, Kind, Paid to with the note under it, How, Amount), newest first
  with its arrow from the first load; a tap on a heading sorts every expense by it in the database, 50 load at a time
  (TABLE READ RULE). A cancelled one stays, faded, with "Cancelled"; tapping another opens Cancel. Under it: "50 of 80
  expenses" and "This month: X" (expenses not cancelled since the 1st, in the base currency, in the business's time
  zone). Why: the screen used to read the newest 400 only, so an older expense was never seen.
- **Cash drawer** (the detail column): "Counted from every payment, expense and cash move"; the cash per currency and
  the staff's tips to hand out; the cash put in, taken out or tips handed out (with the payment method on tip payouts; tap to cancel); **Cash in or out**.
- **Windows** (ADD AND CHANGE IN A WINDOW): an expense (kind, paid to, a note, paid by, the number pad with the currency
  beside the amount); the kinds (add, rename, remove: old expenses keep theirs); cash in or out (put in, taken out, tips
  paid — with Cash, Card or Transfer for tip payouts, 0444: only Cash moves the cash drawer; what is in the drawer or tips
  left now; the pad); cancel (a reason; cash comes back to the drawer, or for a non-cash tip payout only tips go back up).
  With no kind yet, the expense window says so and shows **Add kind**: the Kinds window opens over it with Back, and Back
  returns to the expense with what was typed and a kind chosen (owner, 2026-12-07). Why: every expense needs a kind;
  before, a new business typed the whole expense and Save only answered KIND_REQUIRED, with no way to make one there.
- **Help** (CLAUDE.md section 7, HELP IS QUESTIONS; owner, 2026-12-13, the first page with it; every page since): the `?` opens the
  `HelpPanel` (a question opens alone, with Back; opening a window puts the help beside it) with six questions: record money spent, cash in or out of the drawer, hand out tips, fix a row saved by
  mistake, add / rename / remove a kind, where a supplier's invoice is paid. The windows have no `?` of their own.
  Why: the owner wants how to do things and in what order, not each button described.
- Every add and cancel carries a request key; a double tap or "Try again" saves it once. Why the cancels too (0248): a cancel whose reply was lost answered Try again with
  "Already cancelled", so staff could not tell whether it worked; now Try again shows it cancelled.
  The drawer never goes below zero and tips
  handed out never above the tips (the database refuses: INSUFFICIENT_FUNDS, TIPS_EXCEEDED).
  Changed and tapped again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved:
  the page reloads to show what was saved, and the next tap gets a new key (REQUEST KEY RULE). Why: with the old list
  still showing, staff would type the same thing again by hand.
  The key is kept until it is saved, also when its window is closed and opened again, and after any failed try the page
  reads again what it shows (2026-12-11, guarded by apps/staff/app/request-key.test.ts). Why: opening a window made a
  new key, so the same thing typed again after a lost reply was saved twice. Example: a 15,000 expense (expenditure.amount) is saved, its
  reply lost; Add expense closed and opened again, 15,000 again: business_summary.balance went down 30,000.
  Each action has its own key (an expense, cash moved, a kind added, and one per row for its cancel); a save forgets only its own
  (2026-12-15, request-key.test.ts). Why: one key for the whole page was cleared by any other save. Example: the 15,000
  is saved, its reply lost; a kind is renamed, and the 15,000 saved again took 30,000 out of the drawer.
  What stays (the rule's own cost): the same action on the same thing with the same values, right after a lost reply, is taken as
  its Try again while its window stays open; once that window was closed, the page says so (below).
- A key kept through a closed window is said, never answered "saved" in silence (owner, 2026-12-15; RequestKeys in
  shared/services/request-key.ts, guarded by apps/staff/app/request-key.test.ts): the database answers such a key with the
  first try's result, whether this tap is that retry or a new action with the same values. So the window stays open with
  "Saved as one with your earlier try, whose answer was lost. Is this another one? Tap the button again." (SAVED_WITH_EARLIER),
  and the next tap is a new action with a new key. Why: the second of two equal actions was lost while the screen said it
  was saved. Example: 5,000 to Ali for a delivery (expenditure.amount) is saved at 14:00, its reply lost and the window closed; at 16:00 a second 5,000 to Ali was answered "Expense saved" with no row added, so the drawer held 5,000 less than business_summary.balance.

- After a save fails, its fields freeze (FREEZE RULE, owner, 2026-12-16; sql/RULES.md): "Try again"
  sends the exact same request with the same key, and the fields cannot be changed. To change
  anything, staff close the window (cancel) and start fresh with a new key. Why: the key does not
  carry the typed values, so a value changed after a lost reply and retried was answered with the
  first try's result: the screen said "saved" and the change was never saved.
  Only when no answer came (owner, 2026-12-18; RequestKeys.failed, apps/staff/app/request-key.test.ts): a refusal from the
  database saved nothing, so its fields stay open and the next tap gets a new key. Why: the window asked to change what it
  had locked. Example: an expense refused with INSUFFICIENT_FUNDS locked the amount it said to lower.
## Each device
Large screen: the table beside the drawer (340px). Tablet: the expenses as one list with its sort picker beside the
drawer. Phone: Expenses or Drawer as a switch, sliding from one to the other; every sheet measured at 390×844 with no
scroll (labels the pills already say are kept for screen readers only). The kinds are no longer a filter: the studio's
design has none, and the table sorts by Kind.

## Answers
INVALID_VALUE, NOT_FOUND, NEGATIVE_VALUE, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, RATE_MISSING, ALREADY_CANCELLED,
ALREADY_A_REVERSAL, CURRENCY_INACTIVE (a cancel that would put money back into a currency the owner turned off: "turn it on again in Settings", CURRENCY OFF RULE, 0269; why: the money landed where "Take out" could not reach it), and the page's own AMOUNT_REQUIRED, NAME_REQUIRED, KIND_REQUIRED, RECEIVER_REQUIRED, plus the shared
ones; anything else UNKNOWN.

## Known limits
The receiver is typed as a name (picking a staff member as `p_id_staff_receiver` is not wired into the form yet). Dates show
in the business's own time zone (`shared/services/zone.ts`), wherever the device is.
