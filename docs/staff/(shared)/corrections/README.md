# Corrections (`apps/staff/app/(shared)/corrections/`)

What it is for: fixing a bill that is already closed: money back for a complaint, items that come back, a payment saved
wrong. Every business type uses it. (A customer's debt is written off on the Customers page.)

- Who sees it: staff with `corrections` (list_closed_bills, refund_bill, return_items and correct_transaction refuse
  others); a payment fixed to a smaller amount writes the gap off, which also needs `write_off_bill`.
- Data: `shared/services/corrections.ts` (`page`: list_closed_bills, sorted, counted and paged by the database, TABLE READ
  RULE; `refund`, `returnItems`, `fixPayment`), `bills.bill` for the bill's items and money rows, and `customers.currencies`
  for the base currency the totals are in.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** Today / 7 days / 30 days and a **Bill number** search (a number finds its bill in any period).
- **Closed bills:** the shared Table (Bill, Closed, Where: a table or takeaway, Total after discounts), newest first, 50 at
  a time; "3 of 3 closed bills" under it (on the phone only the count above the list: owner, 2026-12-07, the same count
  twice on one small screen was noise).
- **The bill picked** (the detail column; the first until one is tapped): its items and total (and its discount), then
  its money rows. A payment not cancelled shows a chevron: a tap opens its fix. A change row goes with its payment and is
  never fixed alone (the database refuses it), so it has no chevron; nor do debts, refunds and tips. **Items back** and
  **Money back** at the foot.
- **Windows** (ADD AND CHANGE IN A WINDOW), each needing a why (NOTE_REQUIRED):
  - Money back: how it is given back and the amount on the pad (base currency); the bill stays and its discount grows by
    it (refund_bill; MONEY BACK). Never more than the bill (INVALID_VALUE).
  - On a bill settled partly by debt or write-off, both windows say "Up to X comes off this bill's debt and write-off
    first; only the rest is handed back" (X: the bill's debt and write-off rows; at most, since part of the debt may be
    paid since). Why: the database takes it off those first (fn_money_back), but the windows only asked "given back by
    cash", so a cashier could hand over cash that only came off Omar's debt (owner, 2026-12-07).
  - On a bill whose debt was forgiven and whose customer was then removed, Money back and Items back say "This customer
    was removed" (CUSTOMER_REMOVED, 0252), and so does Fix a payment on their debt. Why: what goes back comes off what was
    forgiven, which a removed customer's debt can no longer change; before 0252 it showed "Something went wrong".
  - Items back: a −/+ count per item (never more than sold), "Can be sold again" (off: counted as damaged), how the money
    goes back (return_items).
  - Fix a payment: what it was, the right method and amount (in its own currency); the old row is cancelled and a right
    one saved; paid short is written off, paid above goes back by the right method (correct_transaction).
- Every correction carries a request key: a double tap or "Try again" saves it once. After it, the bill's detail and its
  total in the list are read again.
  Changed and tapped again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved:
  the page reloads to show what was saved, and the next tap gets a new key (REQUEST KEY RULE). Why: with the old list
  still showing, staff would type the same thing again by hand.

## Each device
Large screen: the table beside the bill picked (340px column). Tablet: the bills as one list with its sort picker. Phone:
the period under the large title, the search and the list, then the bill with Back. Measured with no page scroll at
390×844, 820×1180 and 1180×820.

## Answers
INVALID_VALUE, NOT_FOUND, NOTE_REQUIRED, INSUFFICIENT_FUNDS, ALREADY_CANCELLED, RATE_MISSING, and the page's own
AMOUNT_REQUIRED, ITEMS_REQUIRED, plus the shared ones; anything else UNKNOWN.

## Known limits
Only payments are fixed here; a debt on the wrong customer, a refund or a tip saved wrong are fixed by cancelling it on
the bill (cancel_transaction) and saving it again. A payment's currency is kept as it was.

**2026-12-01:** the + button's word is `more_one` ("One more"), never `more`: a page key named like a shell word replaces
it, and the phone's More tab read "One more" on this page. Guard: `shared/ui/shell-words.test.ts`.
A closed bill with no table reads "Takeaway" in its "where" column, even when it was ordered at a table (`isTakeaway`; owner,
2026-12-01: "takeaway everywhere"); a delivery keeps "Delivery".
