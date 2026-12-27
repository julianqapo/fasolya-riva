# Corrections (`apps/staff/app/(shared)/corrections/`)

What it is for: fixing a bill that is already closed: money back for a complaint, items that come back, a payment saved
wrong; and giving back an online payment that reached no bill. Every business type uses it. (A customer's debt is written off on the Customers page.)

- Who sees it: staff with `corrections` (list_closed_bills, refund_bill, return_items, correct_transaction,
  list_overpaid_bills, refund_overpayment, list_late_online_payments and give_back_online_payment refuse others); a payment fixed to a smaller amount writes the gap off, which this page's permission, `corrections`, covers too (ONE WRITE-OFF PERMISSION RULE, 0261).
- Data: `shared/services/corrections.ts` (`page`: list_closed_bills, sorted, counted and paged by the database, TABLE READ
  RULE; `refund`, `returnItems`, `fixPayment`; `overpaidBills`: list_overpaid_bills, `refundOverpayment`:
  refund_overpayment (0424: late online payments recorded on reservation_transaction as type = 'overpayment'); legacy
  `latePayments`: list_late_online_payments, `giveBack`: give_back_online_payment), `bills.bill` for the bill's items and money rows, and `customers.currencies`
  for the base currency the totals are in.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** Today / 7 days / 30 days and a **Bill number** search (a number finds its bill in any period).
- **Paid online, not on a bill** (owner, 2026-12-13; ONLINE PAYMENT GATEWAY RULE point 10, 0303): shown only when there is one,
  above the closed bills, sliding in (`Reveal`). Each row: the amount, then the provider, where (table or takeaway), the
  customer's nickname and when it was paid, and **Give back**. A debt's payment (0321) says "Debt of Ahmed, already paid"
  instead of the table and nickname: it came while the cashier took the same debt in cash. Why: the table was the one of the
  bill the debt came from, closed long ago, so staff could not tell what it was. The same count stands beside Corrections in the menu
  (`nav-counts.logic.ts`; a login without `corrections` is asked once, then never again). Why: a customer paid with ZainCash,
  FastPay or Qi Card after the cashier closed the bill, so the money is in the business's account but on no bill. Example:
  Sara pays 18,000 IQD with ZainCash as table 4 is closed with cash; the row reads "18,000 IQD · ZainCash · Table 4 · Sara".
- **Closed bills:** the shared Table (Bill, Closed, Where: a table or takeaway, Total after discounts), newest first, 50 at
  a time; "3 of 3 closed bills" under it (on the phone only the count above the list: owner, 2026-12-07, the same count
  twice on one small screen was noise).
- **The bill picked** (the detail column; the first until one is tapped; only ever that bill's own answer, `useRecord`,
  shared/ui/record.ts, owner 2026-12-09. Why: a slow answer for bill 412, tapped just before 415, showed 412's money under
  "415", and Money back saved on 412): its items and total (and its discount), then
  (a window opened for a bill keeps that bill, `corrections.pin.ts`, 2026-12-23: it reads and saves on it whatever the list
  shows by then. Why: the list is read again when the network comes back; a bill closed meanwhile became the first row
  under an open Money back window, and "Try again" after a lost answer gave bill 412's 5,000 back on bill 413 too)
  its money rows. A payment not cancelled shows a chevron: a tap opens its fix. A change row goes with its payment and is
  never fixed alone (the database refuses it), so it has no chevron; nor do debts, refunds and tips. A debt row shows whose
  debt it is under its name, and a debt row below 0 says "Off the debt": what money back took off that person (SEVERAL ON
  THE TAB RULE). Why: with two people on one bill, "Debt 8,000" twice, one of them really −8,000, read as 16,000 more owed.
  **Items back** and **Money back** at the foot.
- **Windows** (ADD AND CHANGE IN A WINDOW), each bill's window needing a why (NOTE_REQUIRED):
  - Give back (an online payment on no bill): how it went back, **In cash** (the drawer goes down by it, so the night's count
    is right) or **In <provider>'s app** (nothing leaves the drawer: staff sent it back in the provider's own app), then
    **Given back** (give_back_online_payment). No note: the payment says what it was. A drawer holding less gets its own
    line ("Not enough cash in the drawer. Send it back in the provider's app instead", INSUFFICIENT_FUNDS); another tablet
    that gave it back first gets PAYMENT_ALREADY_GIVEN_BACK. Its request key belongs to the payment: "Try again" on the same
    one sends the same key, another payment its own. On a hybrid business the tablet asks its shop PC, which lowers its own
    drawer, once, and saves it only when the cloud marked the payment; meanwhile no other tablet can take the drawer's cash
    (owner, 2026-12-19; shop-pc/server/src/cloud/online-payments.ts).
  - Money back: how it is given back and the amount on the pad (base currency); the bill stays and its discount grows by
    it (refund_bill; MONEY BACK). Never more than the bill (INVALID_VALUE).
  - **Off their debt first** (SEVERAL ON THE TAB RULE, 0253): on a bill some of which went on people's debt, Money back,
    Items back and Fix a payment (when the amount goes up) list everyone who still owes on this bill, the first put on it
    first, each ticked with "owes X" and a field "How much off their debt". Untick a person to leave their debt as it is;
    type a part to take exactly that off; leave it empty to take all they owe of what goes back. The rest goes back by the
    way chosen. Checked first on the screen: a part above what they owe (MORE_THAN_OWED), parts above what goes back
    (TAB_MORE_THAN_BACK); then by the database: someone paid part meanwhile (BILL_CHANGED, the bill is read again), more
    money back than came in on the bill (REFUND_MORE_THAN_PAID: take the rest off a debt). Why: before 0253 only the
    first person on the bill's debt was looked at, so with Ali 40,000 and Omar 10,000 on it, 50,000 back took Ali's 40,000
    and handed 10,000 from the drawer while Omar still owed 10,000. Example: 30,000 back with Omar unticked comes off Ali's
    debt only.
  - On a bill settled partly by a write-off, both refund windows say "Up to X written off on this bill comes off that
    first; only the rest is handed back" (X: the bill's write-off and forgiven debt rows). Why: the database takes it off
    those after the debts (fn_money_back), but the windows only asked "given back by cash", so a cashier could hand over
    cash for a meal that was never paid (owner, 2026-12-07).
  - On a bill whose debt was forgiven and whose customer was then removed, Money back and Items back say "This customer
    was removed" (CUSTOMER_REMOVED, 0252), and so does Fix a payment on their debt. Why: what goes back comes off what was
    forgiven, which a removed customer's debt can no longer change; before 0252 it showed "Something went wrong".
  - Items back: a −/+ count per item (never more than sold), "Can be sold again" (off: counted as damaged), how the money
    goes back (return_items). An item sold by weight shows its own decimals (0.5, 1.5, 0.125: the shared `formatQuantity`),
    and + adds one at a time up to what was sold, so its last step is what is left (`corrections.items.ts`, 2026-12-15).
    Why: + always added 1 and the count had no decimals, so 0.5 kg of nuts showed "1", + sent 1 (refused, INVALID_VALUE),
    and 1.5 kg went 1 → 2: it could never be given back whole. Example: 1.5 kg goes 0 → 1 → 1.5, and − goes 1.5 → 0.5 → 0.
  - Money back and Items back also ask "Given back in": the currency, when the business uses more than one (owner,
    2026-12-09; REFUND CURRENCY RULE, 0276). The amount stays in the base currency; the database turns it into that
    currency at the owner's rate (never less, in steps of 0.01), cash comes out of that currency's drawer
    (INSUFFICIENT_FUNDS when it has too little), and the message after saving says what to hand over ("Hand over $3.82").
    Why: the money went back only in dinars on the record, so a cashier who handed back dollars left both drawers wrong.
  - Fix a payment: what it was, the right method and amount (in its own currency); the old row is cancelled and a right
    one saved; paid short is written off, paid above goes back by the right method, in the payment's own currency
    (correct_transaction).
    For money in another currency, "Count it at today's rate" (owner, 2026-12-09; WRONG RATE CORRECTION RULE, 0274): for a
    payment saved while the owner's rate was mistyped, it is counted again at today's rate, even with the same amount; the
    database writes off what that leaves short, or gives the extra back the way it was paid. Needs corrections, as a
    write-off does. Why: such a payment could never be fixed. Example: the dollar typed 13,100 for 1,310 made $5 count
    65,500; fixed, it counts 6,550 and 58,950 is written off, so the reports show the loss.
- Every correction carries a request key: a double tap or "Try again" saves it once. After it, the bill's detail and its
  total in the list are read again.
  Changed and tapped again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved:
  the page reloads to show what was saved, and the next tap gets a new key (REQUEST KEY RULE). Why: with the old list
  still showing, staff would type the same thing again by hand.
  The key is kept until it is saved, also when its window is closed and opened again, and after any failed try the page
  reads again what it shows (2026-12-11, guarded by apps/staff/app/request-key.test.ts). Why: opening a window made a
  new key, so the same thing typed again after a lost reply was saved twice. Example: 5,000 back in cash
  (reservation_transaction.type 'refund') is saved, its reply lost; the window closed and opened again, saved again: 10,000 left
  the drawer (business_summary.balance).
  Each action has its own key (one per bill for its money back, one per bill for its items back, one per payment for its fix); a save forgets only its own
  (2026-12-15, request-key.test.ts). Why: one key for the whole page was cleared by any other save. Example: the
  5,000 back on bill 12 is saved, its reply lost; a payment on bill 15 is fixed, and the 5,000 saved again: 10,000 left the drawer.
  What stays (the rule's own cost): the same action on the same thing with the same values, right after a lost reply, is taken as
  its Try again while its window stays open; once that window was closed, the page says so (below).
- A key kept through a closed window is said, never answered "saved" in silence (owner, 2026-12-15; RequestKeys in
  shared/services/request-key.ts, guarded by apps/staff/app/request-key.test.ts): the database answers such a key with the
  first try's result, whether this tap is that retry or a new action with the same values. So the window stays open with
  "Saved as one with your earlier try, whose answer was lost. Is this another one? Tap the button again." (SAVED_WITH_EARLIER),
  and the next tap is a new action with a new key. Why: the second of two equal actions was lost while the screen said it
  was saved. Example: 5,000 back on bill 12 (reservation_transaction.type 'refund') is saved, its reply lost and the window closed; a second 5,000 back on the same bill was answered with the hand-over line, and the cashier handed it over while nothing was saved.

- After a save fails, its fields freeze (FREEZE RULE, owner, 2026-12-16; sql/RULES.md): "Try again"
  sends the exact same request with the same key, and the fields cannot be changed. To change
  anything, staff close the window (cancel) and start fresh with a new key. Why: the key does not
  carry the typed values, so a value changed after a lost reply and retried was answered with the
  first try's result: the screen said "saved" and the change was never saved.
  Only when no answer came (owner, 2026-12-18; RequestKeys.failed, apps/staff/app/request-key.test.ts): a refusal from the
  database saved nothing, so its fields stay open and the next tap gets a new key. Why: the window asked to change what it
  had locked. Example: money back refused with INSUFFICIENT_FUNDS locked the amount it said to lower.
## Each device
Large screen: the table beside the bill picked (340px column). Tablet: the bills as one list with its sort picker. Phone:
the period under the large title, the search and the list, then the bill with Back. Measured with no page scroll at
390×844, 820×1180 and 1180×820.

## Answers
PAYMENT_ALREADY_GIVEN_BACK, PAYMENT_NOT_LATE (the payment reached a bill meanwhile), HYBRID_READ_ONLY (on a hybrid business's
cloud address: Give back is made at the shop), INVALID_VALUE, NOT_FOUND, NOTE_REQUIRED, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, CHANGE_NEEDS_CASH (a cash payment that gave change
cannot become card or transfer: cancel it and take it again; before, "Something went wrong"), CUSTOMER_INACTIVE (a debt moved onto an inactive customer: "turn on Active in
Customers → Edit, or choose another customer"; before, it said "removed"),
DEBT_ALREADY_PAID, ALREADY_CANCELLED, RATE_MISSING, CURRENCY_INACTIVE (fixing a
payment whose currency the owner has turned off: "turn it on again in Settings", 0260; why: it said "changed on another
device" while the currency was only off. Example: Ahmed's $50 card payment, dollars off, fixed to cash), and the page's own
AMOUNT_REQUIRED, ITEMS_REQUIRED, PRODUCT_REMOVED (items of a product removed since never come back, owner 2026-12-15: REMOVED
PRODUCT RULE, 0346; Money back still works), plus the shared ones; anything else UNKNOWN.

## Known limits
Only payments are fixed here; a debt on the wrong customer, a refund or a tip saved wrong are fixed by cancelling it on
the bill (cancel_transaction) and saving it again. A payment's currency is kept as it was.

**2026-12-01:** the + button's word is `more_one` ("One more"), never `more`: a page key named like a shell word replaces
it, and the phone's More tab read "One more" on this page. Guard: `shared/ui/shell-words.test.ts`.
A closed bill with no table reads "Takeaway" in its "where" column, even when it was ordered at a table (`isTakeaway`; owner,
2026-12-01: "takeaway everywhere"); a delivery keeps "Delivery".
