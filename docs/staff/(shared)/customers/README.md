# Customers (`apps/staff/app/(shared)/customers/`)

What it is for: the business's own customers (people without the app included) and what each still owes, bill by bill.
Every business type uses it.

- Who sees it: staff with the customer and debt permissions the database checks (NO_PERMISSION otherwise).
- Data: `shared/services/customers.ts` (`currencies`, `rates`, `list`, `findOrAdd`, `update`, `debts`, `payDebt`, `writeOff`):
  reads `business_customer`, `reservation_transaction` (debt, debt_payment, debt_write_off; reversals left out),
  `currency`, `exchange_rate` (to work out the change); writes only through find_or_create_business_customer, update_business_customer, record_debt_payment,
  write_off_debt.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **The top bar:** at its end, beside the `?`: All, Owe and Off with their counts, the search (name or phone) and
  + Customer.
- **The table (large screen):** the shared Table (STRICT SCREEN RULES 18): Name, Phone, Note, Owes; tapping a heading
  sorts every customer by it, with its arrow; 50 at a time as the person scrolls; "12 of 12 customers · They owe: X"
  under it. The database filters, sorts, searches, counts and pages them (list_customers, TABLE READ RULE), and only
  for those the customer list's read policy lets in (DEBT CUSTOMER READ RULE).
- **The chosen customer (the detail column, the first until one is tapped):** the phone, the name and what they owe;
  the note; their debts, oldest first, each bill and since when: a tap chooses the bill (an orange edge), the oldest
  chosen at first; **Edit**, **Write off** and **Pay debt** for the chosen bill. Why one bill at a time: a payment and
  a write-off are recorded against a bill (record_debt_payment, write_off_debt).
  The debts shown are always the ones read for the customer in the heading, and a Pay debt or Write off window saves on the
  customer it was opened for (`useRecord`, shared/ui/record.ts; owner, 2026-12-09). Why: a slow answer for Sara, tapped just
  before Ali, listed Sara's bills under Ali, and Pay debt then mixed the two and was refused.
- **Windows** (ADD AND CHANGE IN A WINDOW): Add customer (name, phone: a phone already saved finds that customer; a
  name another customer has, capitals ignored, is refused and staff write the full name, CUSTOMER_NAME_TAKEN: CUSTOMER
  NAME RULE. Why: with two "Omar", nobody knows whose debt is whose. Example: "omar" is refused while Omar is in the
  list; "Omar Saleh" is added);
  Edit (also the note, Active with "An inactive customer gets no new debt" under it, Remove: someone who owes cannot be removed, CUSTOMER_HAS_DEBT. Remove asks first in a red window of its own, "Remove Sara"
  with "They go from the list for good", Back to the edit window keeping what was typed; it removes the customer as saved,
  never with half-typed edits. Why: one tap reaching for Save removed the customer at once, owner 2026-12-09); Take payment (paid by,
  the number pad with the currency beside the amount, what is owed in view; part of it is allowed, never more:
  DEBT_OVERPAY. Cash worth more than is owed shows "Give back 11,200 IQD", worked out in the base currency at the
  owner's rate, and saves it as change with the payment (CHANGE GIVEN BACK RULE, 0258); a card or transfer worth more
  shows "A card or transfer pays no more than is owed". Why: a debt payment has no tip, and a customer paying with a
  foreign note needs local change. Example: Ahmed owes 15,000 and hands $20 (26,200 at 1,310); Lana gives 11,200 IQD
  back, and the night's count shows $20 in and 11,200 IQD out. "Change in" picks the change's currency, any the owner set
  a rate for, when the business uses more than one (owner, 2026-12-09; CHANGE CURRENCY RULE, 0278): the window shows the
  smallest amount in it worth the extra, and the database counts it as exactly the extra, so the debt ends paid. Example:
  20,000 IQD on a 15,000 debt, change in dollars: "Give back $3.82". An empty drawer refuses the change, INSUFFICIENT_FUNDS); If
  the currencies or rates could not be read, the window says so with Try again (and tries again as it opens), and Pay waits.
  Why: it opened empty and Pay did nothing, with no message, after the line dropped for a second at page open; Write off (amount, a required reason, a warning). Each payment and write-off carries a request key.
  Changed and tapped again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved:
  the page reloads to show what was saved, and the next tap gets a new key (REQUEST KEY RULE). Why: with the old list
  still showing, staff would type the same thing again by hand.
  The key is kept until it is saved, also when its window is closed and opened again, and after any failed try the page
  reads again what it shows (2026-12-11, guarded by apps/staff/app/request-key.test.ts). Why: opening a window made a
  new key, so the same thing typed again after a lost reply was saved twice. Example: Omar pays 25,000 (reservation_transaction.amount,
  type 'debt_payment'), its reply lost; Pay debt closed and opened again, 25,000 again: business_customer.debt went down 50,000.
  Each action has its own key (one per customer and bill, for a payment or a write-off); a save forgets only its own
  (2026-12-15, request-key.test.ts). Why: one key for the whole page was cleared by any other save. Example: Omar's
  25,000 is saved, its reply lost; another customer's phone is changed, and the 25,000 saved again took 50,000 off his debt.
  What stays (the rule's own cost): the same action on the same thing with the same values, right after a lost reply, is taken as
  its Try again while its window stays open; once that window was closed, the page says so (below).
- A key kept through a closed window is said, never answered "saved" in silence (owner, 2026-12-15; RequestKeys in
  shared/services/request-key.ts, guarded by apps/staff/app/request-key.test.ts): the database answers such a key with the
  first try's result, whether this tap is that retry or a new action with the same values. So the window stays open with
  "Saved as one with your earlier try, whose answer was lost. Is this another one? Tap the button again." (SAVED_WITH_EARLIER),
  and the next tap is a new action with a new key. Why: the second of two equal actions was lost while the screen said it
  was saved. Example: Omar pays 10,000 of his debt (business_customer.debt) at 14:00, its reply lost and the window closed; at 18:00 he pays 10,000 more: before, "Paid" was shown and his debt went down only once.

- After a save fails, its fields freeze (FREEZE RULE, owner, 2026-12-16; sql/RULES.md): "Try again"
  sends the exact same request with the same key, and the fields cannot be changed. To change
  anything, staff close the window (cancel) and start fresh with a new key. Why: the key does not
  carry the typed values, so a value changed after a lost reply and retried was answered with the
  first try's result: the screen said "saved" and the change was never saved.
  Only when no answer came (owner, 2026-12-18; RequestKeys.failed, apps/staff/app/request-key.test.ts): a refusal from the
  database saved nothing, so its fields stay open and the next tap gets a new key. Why: the window asked to change what it
  had locked. Example: Pay debt refused with DEBT_OVERPAY locked the amount it said to lower.
## Each device
Large screen: the table beside a 340px detail column, each scrolling inside itself. Tablet: the same, touch-sized, the
customers as one rounded list with its sort and "50 of 120" above it. Phone: All, Owe, Off under the large title and + Customer in the action bar at the bottom (owner, 2026-12-06); why the action bar: the page's main action sits under the thumb on every phone page, as on the Bill; in the band it sat at the top, out of reach, and pushed the list down. Then, under the large
title, the search and the list; a tap slides the customer in as its own screen with Back; windows as sheets.

## Answers
INVALID_VALUE, NOT_FOUND, CUSTOMER_HAS_DEBT, CUSTOMER_NAME_TAKEN, DEBT_OVERPAY, NEGATIVE_VALUE, RATE_MISSING, NOTE_REQUIRED, and the page's own
NAME_REQUIRED, AMOUNT_REQUIRED, plus the shared ones; anything else UNKNOWN.

## Known limit
Dates show in the business's own time zone (`shared/services/zone.ts`), wherever the device is.
