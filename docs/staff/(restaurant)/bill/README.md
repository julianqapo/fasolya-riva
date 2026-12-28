# Bill (`apps/staff/app/(restaurant)/bill/`)

What it is for: one table's or takeaway order's bill (`/bill/?id=12`, opened from the Floor): what was sent to the
kitchen, what was paid, what is left, and closing it.

- Who sees it: restaurant staff; sending needs `take_orders`, payments and closing their own permissions (the database
  refuses otherwise: NO_PERMISSION).
- Data: `shared/services/bills.ts` (`bill`, `send`, `cancelLine`, `setDiscount`, `removeDiscount`, `pay`, `cancelMoney`,
  `close`, `watch`, `debts`, `askDebt`, `removeDebt`), `menu.ts` (`load`, for the dish picker), `customers.ts` (`list`, `findOrAdd`, for a debt).
  Reads `reservation`, `reservation_order`, `reservation_transaction`, `reservation_discount`, `currency`; writes only
  through send_order, cancel_order_line, set_discount, remove_discount, record_payment, cancel_transaction, close_bill,
  find_or_create_business_customer, ask_debt, remove_debt_request (and reads list_bill_debts). Live: a change on another tablet refreshes the bill (Realtime).
- The id is read in the browser (the staff app is plain files: no path part per bill, CLAUDE.md section 2).

## What staff see and do (as designed in `parked/apple-design/`, owner 2026-11-27)
- **Top bar:** as designed: a Back chevron to the Floor before "Table 5 · Menu", and the dish search at the end beside
  the `?` (the phone: "← Floor" with its word); under it the sections as chips (on the phone across the full width, white
  on the page colour, with no strip of their own: owner, 2026-12-06; a strip there stopped halfway and looked broken). The bill's heading: "Open since 19:42".
- **The menu:** the dishes as compact row cards on every screen: a small square beside the name and price (the phone
  owner, 2026-12-06; the large screen and tablet owner, 2026-12-07), so about three times as many dishes fit: the tall
  picture area showed two dishes per screen on a phone, and ten where thirty fit on a large screen, mostly empty black.
  The square shows the dish's main photo, cut to fit and fading in once loaded, else its icon (a chef's hat for a dish made
  here, a box for one from stock; owner, 2026-12-13). Why: a waiter finds the Ayran by its glass faster than by its name;
  the photo was added on the Menu page and the Bill showed only a box.
  **List or cards** (owner, 2026-12-13): the switch at the end of the section chips (shared `ViewSwitch`, remembered on the
  device, rows by default) shows the dishes as cards instead: each dish's main photo big and square, its name and price
  under it. Why: a waiter wants to see the dish clearly, and rows keep three times as many on screen; each picks.
  **Only + adds (owner, 2026-12-14: "only make the add button add the product, everything else will open the image
  modal"):** each dish has a small + (at the end of its row; on a card, on the photo's top corner), and only it puts one
  under **Not sent yet** in the bill beside it (CLAUDE.md section 6, rule 16's one exception: a waiter taps dish after dish,
  and a window per dish would hide the bill they are building). Tapping the rest of the dish, its photo, name or price, in
  either view, opens a window just as big as its square photo, with rounded corners, holding all of its photos (shared
  `PhotoSlides`): swipe, the arrows or the keyboard's arrows, a dot per photo, and at its foot the price with **Add to
  bill**, or − and + once the dish is under Not sent yet. A dish without a photo does nothing when tapped; only its + adds
  it. Why: one way to add, the same as the customer app's menu; a tap meant to look must never put a dish on the bill.
  Once the dish is under Not sent yet, its + fades out (keeping its place) and − its count + shows under it. Prices come from the menu: the page never sends a price (MINIMUM
  INPUT RULE). Only dishes that can be sold now are shown: active, with a price, and a kitchen cost (made here) or stock
  (bought), as the database says (list_products_on_sale; owner, 2026-12-13). Why: Send refused the rest. Example: Ayran had
  no kitchen cost; the waiter tapped it and Send answered "Ayran has no kitchen cost yet". The Menu page says why a dish is missing.
- **Table QR code:** a QR icon at the end of "Bill — Table 5" (on the phone, in the top row before the "?") opens the
  table's join code, `go.fasolya.com/<slug>/join/<bill>/<code>` (HOW A CUSTOMER JOINS A BILL, sql/tables/join_table.sql).
  The guest scans it with their phone's camera, joins this bill, sees it and orders from their phone. Only on an open
  bill at a table (a takeaway has nobody seated to join); the code stops working when the bill closes (JOIN CODE RULE).
  Why: without it no guest can join a table, so the customer app's table page, gifts and chat are never reached.
  The customer app's address comes from `NEXT_PUBLIC_CUSTOMER_URL` (`http://localhost:3200` while developing).
- **Print:** a printer icon before the QR code (on the phone, after Back): **Print the bill** while it is open, **Print the
  receipt** once it is closed, on the printer chosen for bills on the Printers page (print_bill_again, sql/RULES.md: BILL PRINT
  RULE). Any staff member may; each print leaves a Log row. Faded on a bill with no dishes and on a view-only screen. Why: the
  paper got wet, the customer wants a copy, or the printer was off when they asked. The bill prints by itself when someone
  asks for it (Wants bill, or the customer's app) and the receipt when the bill closes; this button is only for again.
- **− and + on both sides (owner, 2026-12-13):** a dish under Not sent yet shows − its count + on its card in the menu (the
  card's edge turns orange) and at the start of its line in the bill; at one, − is a bin and takes it off. Why: "the staff
  work as fast as possible"; changing how many took a tap on the line, the window's + and Done. Example: a table of four
  wants two more teas; the waiter taps + twice on the Tea card, without leaving the menu.
- **The bill column (right):** "Bill — Table 5", then **Not sent yet** (each with − how many +; no "New" badge, since the heading already says it (owner, 2026-12-06: the same fact twice per dish is noise); tapping its name opens
  its window: − / +, a note for the kitchen with the saved notes as chips under it (a tap adds one: Menu, Notes),
  Remove, Done), **In the kitchen** (each sent line with Cooking or Ready;
  tapping one opens **Cancel, not made** (stock goes back) or **Cancel, wasted** (stays used), with the warning that it
  cannot be undone), and **Money** (every payment, debt or write-off; a cancelled one stays struck through; tapping one
  opens **Cancel payment**, a reason and a warning; a write-off is cancelled only by a login that may also write one off,
  'corrections' (WRITE-OFF PERMISSION RULE, 0268: a waiter who could only cancel payments brought a forgiven debt back); it carries a request key, so Try again after a lost reply shows it
  cancelled, never "Already cancelled").
- **Totals:** Subtotal, Discount (Add, or the discount: opens its window, percent or amount, before and after in view,
  Remove), Paid, and Left to pay (or Total) in large type.
- **Pay** opens Take payment: paid by (cash, card, transfer), the number pad (`AmountPad`) with the currency beside the
  amount, "Exactly …" to fill what is left. Cash above what is left asks what happens to the extra (shown in the base
  currency at the owner's rate): all as a tip, all given back, or a set amount back and the rest as a tip; a card, a
  transfer or a bill with nothing left keeps it as a tip. Why: the extra is never left on the bill, so a bill paid in
  dollars always closes. Example: $30 for a 31,500 bill; the cashier gives 7,000 back and the rest is the waiter's tip.
  Given back, "Change in" picks the currency, when the business uses more than one (owner, 2026-12-09; CHANGE CURRENCY
  RULE, 0277): all back shows the smallest amount in that currency worth the extra, which the database counts as exactly
  the extra; part back is typed in that currency. Cash comes out of that currency's drawer (INSUFFICIENT_FUNDS when short).
  Why: change could only be given in dinars. Example: 20,000 IQD on a 15,000 bill, all back in dollars: "Give back $3.82",
  and the bill is paid exactly 15,000.
- **Send to kitchen · n** sends every line not sent yet in one go (SEND ORDER RULE); refused, it says why in a red toast (inside the
  phone's bill sheet, in the sheet), the dishes stay waiting. Why: the button sits on the page, where no window shows a problem;
  before, a dish with no kitchen cost (COST_MISSING) made Send do nothing at all (2026-12-07); the message names the dish, read from the menu's costs ("Tea has no
  kitchen cost yet"), so the waiter knows which of eight to fix. When nothing waits it becomes
  **Close bill**: Total, Paid and Still to settle at the top, then three parts in any mix: Payment (each one saved at once
  with Save payment), Debt (a customer and an amount; the list narrows as a name or phone is typed, and a new customer's name may not be another's, capitals ignored:
  CUSTOMER_NAME_TAKEN, CUSTOMER NAME RULE, so staff pick that one or write the full name. A new customer is saved before
  the close and stays chosen, so if the close is refused, Try again closes on them instead of adding them twice) and Write-off (an amount and a reason; shown only to a login that holds corrections, "Discounts, write-offs, corrections and refunds" (one permission for every write-off, owner 2026-12-09: with two, a login refused a bill's write-off closed it as a debt and wrote the debt off), read once with the page through
  the Staff service's `holds`, so nobody fills in what they cannot save: WRITE-OFF PERMISSION RULE). The debt and the write-off typed come off what is
  left first: the payment's amount, "Exactly …" and its extra are measured against what remains (0232), and an amount the
  window filled in follows it while the debt is typed. Why: otherwise the debtor's part looked like the payer's extra, and
  the tip went into the bill. Example: 31,500 left, 10,000 on Omar's debt, Sara hands 25,000: her share is 21,500, the
  3,500 extra is a tip, all back or part back, and the payment is saved with that share (p_pay_for), so the database splits
  the same way; another tablet paying meanwhile answers BILL_CHANGED and the bill reloads. With all the extra given back the
  share is sent too (0281), so change in another currency counts against her share, not the whole bill. Why: measured against
  the whole bill, $3.82 back counted 5,004.2 and Close refused the 15,000 typed on Ahmed's tab (BILL_UNPAID). Example: 30,000
  left, 15,000 on Ahmed, Sara hands 20,000 IQD and gets $3.82 back: 15,000 is left for Ahmed and the bill closes. A payment typed and not saved yet that
  covers what is left is saved by Close itself: one tap when the table pays it all. Alone, it goes inside close_bill (its
  'payment' way, with `p_pay_for` too since 0412 so another tablet paying part meanwhile answers BILL_CHANGED and saves
  nothing instead of turning the extra into a tip), one transaction, so a refused close saves nothing; beside a debt or write-off it is saved first, with Save
  payment's own request key, so Try again never pays twice (owner, 2026-12-07; before, "Exactly 30,000" was filled in and Close still answered "save the payment
  first"). Close says what still stops it,
  each in its own words: a payment typed that covers only part (SAVE_PAYMENT_FIRST: save it, then settle the rest), money still to settle (BILL_UNPAID), or a
  debt and write-off bigger than what is left (TOO_MUCH_SETTLED, also shown under the totals before Close is tapped); a
  payment when the debt and write-off already cover everything is NOTHING_DUE. The database refuses any close that is not
  exact: less than the bill is BILL_UNPAID, more with no change typed and none kept is PAID_TOO_MUCH ("type the change, or
  keep it as a tip", 0256; why its own: "money still to settle" sent the cashier looking for a missing payment). Money
  typed when nothing is left to pay is BILL_ALREADY_PAID (0257): nothing is saved and the bill is shown again. Why: another
  tablet paid meanwhile; before, Close dropped the money without a word. Example: Omar saves Sara's 45,000, Lana closes with
  Ali's 45,000 cash at the same second; now Lana is told the bill is paid and gives Ali his money back. Paid above the total (a dish cancelled after paying):
  "goes back by" cash, card or transfer, and "Given back in" the currency, when the business uses more than one (REFUND
  CURRENCY RULE, 0276; the message after closing says what to hand over, "Hand over $11.46"). On the phone the number keys fold away while the window needs their room (the
  extra question, a debt's customer list); tapping the amount brings them back, so the window fits a 390x844 phone.
  Why: the customer may pay part, owe part and get part forgiven on one bill. Example: Sara pays $50, Omar 20,000 by
  card, 10,000 goes on Omar's debt and 5,000 is written off. After closing, the floor opens.
- **Several people on the debt** (SEVERAL ON THE TAB RULE, 0253): the Debt part takes as many people as the table needs, each
  with their own part. A customer without the app: choose them, type their part, tap **Add to debts**; they go under "On their
  debt" (tap one to change their part, ✕ takes them off; nothing is saved before Close), and the next person can be chosen.
  A guest with the app is asked their own part on their phone (the amount clears for the next guest) and is on it once they
  confirm. Close sends every part in one call (p_debts; the person still chosen with an amount typed is the last part), so a
  one-person debt is still: choose, type, Close. Still to settle counts every part, also a guest still waiting; Close then
  says DEBT_NOT_CONFIRMED. Why: friends at one table each take their share home; before 0253 the bill went on one person
  only. Example: table 5's 50,000: Sara pays 10,000, 30,000 on Ali's debt, 10,000 on Omar's (he confirms on his phone).
- **A debt on a guest with the app** (DEBT CONFIRMED FIRST RULE): the Debt part lists first "At this table": everyone who
  joined the bill, by the nickname the other guests see, never a phone or an email (list_bill_debts; on a hybrid shop PC the
  PC passes it on, shop-pc/server/src/cloud/debts.ts). Tapping a guest and **Ask to confirm** sends the amount typed to their
  phone (ask_debt; a guest who is an inactive customer is refused at once, CUSTOMER_INACTIVE: "turn on Active in Customers → Edit, or take the
  payment now", so their phone is never asked for a debt Close would refuse): the row says "Waiting for their answer" and the window reads it again every 10 seconds. Once they
  confirm, the row shows their name and the phone they chose to share, and Close puts the debt on them (a business customer
  made from the request; if that name is another customer's, Close switches to Debt on that exact guest, using the database's
  `debt_request` refusal detail or effective-name match, and keeps **Their full name** open across typing and across a second
  clash until the bill closes, the window reopens, or the request is taken back: CUSTOMER_NAME_TAKEN, `bill.seat-name.test.ts`). A denial says
  so. **✕** takes the request back while the bill is open (remove_debt_request), waiting, confirmed or denied; a shared
  phone is erased. "Your customers" below lists the customers without the app, as before. Close is refused, each in its
  own words: DEBT_NOT_ASKED (an amount typed for the guest chosen, not asked yet), DEBT_NOT_CONFIRMED (a guest still waiting),
  DEBT_DENIED, DEBT_AMOUNT_CHANGED (their request changed meanwhile; each guest's part is the amount they confirmed), DEBT_NEEDS_INTERNET (a shop PC that cannot reach the cloud), and picking a guest's own customer row by hand
  is DEBT_NEEDS_CONFIRMATION. Why: joining proves someone sat there, not that they agreed to pay later; and staff must not
  collect guests' numbers, but must have the number of someone who owes. Example: four friends leave table 5; the cashier
  asks Sara for 60,000; Sara taps Confirm and shares 0770…; only then does the bill close, and the phone shows on her row.
- **Expired stock** (owner, 2026-12-15): a product with units past their date says "5 in stock are expired. Check the date before
  serving." under it as it is added, and under its line until it is sent. It never stops the sale, which takes the soonest expiry
  first (EXPIRED STOCK RULE). The count is read with the menu, as the page opens.
  When that count cannot be read, a red line above the dishes says "Expiry dates could not be read, so no dish shows one now.
  Check the date before serving." with Try again, which reads the menu again (2026-12-15, CLEAR ERRORS). Why: the failed read
  looked like "nothing expired". Example: product_finish.item_left 4, expiry_date yesterday, the read timed out on a slow
  tablet, and the chicken showed no warning.
- Every send, payment, close, dish cancel and discount removal carries a request key: a double tap or "Try again" saves
  it once. Why the cancel and the discount too (0251): their Try again after a lost reply said "cancelled on another
  device" or "no discount", so the waiter could not tell whether it worked; now it shows it done. Changed and tapped
  again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved: the screen says so in
  plain words (a shared message; every staff page that sends a key reloads and gives the next tap a new key the same way,
  guarded by apps/staff/app/request-key.test.ts), the bill reloads to show what was saved, the
  dishes waiting are cleared and the payment's amount goes back to what is due. Why: a new key would save it twice.
  Example: 20,000 is saved but its reply is lost; changed to 25,000 and tapped again, the bill shows the 20,000 instead
  of taking 45,000.
- A key kept through a closed window is said, never answered "saved" in silence (owner, 2026-12-15; RequestKeys in
  shared/services/request-key.ts, guarded by apps/staff/app/request-key.test.ts): the database answers such a key with the
  first try's result, whether this tap is that retry or a new action with the same values. So the window stays open with
  "Saved as one with your earlier try, whose answer was lost. Is this another one? Tap the button again." (SAVED_WITH_EARLIER),
  and the next tap is a new action with a new key. Why: the second of two equal actions was lost while the screen said it
  was saved. Example: Ali pays 20,000 in cash (reservation_transaction.amount), the reply is lost and Pay is closed; Sara then pays 20,000 in cash too: before, the screen said "Payment saved" and reservation.paid stayed 20,000 for 40,000 handed over. Send the same: dishes cleared after a lost reply and the same ones added again stay under "Not sent yet" with a red line, and Send sends them as new.
  A discount set again forgets the key of an earlier Remove whose reply was lost (as the Supplier page does). Why: removing the
  new discount answered that first result and left it on the bill. Example: 10% removed (reply lost), set again, then Remove
  said "Discount removed" while its reservation_discount row (value 10) stayed on the bill.
- In the Close window, after a payment is saved the bill is read back for what is left; when it cannot be read back now (no
  answer), the window empties the amount typed and says "Payment saved, but the bill could not be refreshed. Take no more
  money until the new amount shows.", with Try again; Save payment and Close bill wait (and a phone's number pad folds away) until the bill is read, by Try again
  or by itself when the connection returns (2026-12-23, `bill.close-pay.test.ts`). The Payment window closes on a saved
  payment, so there the page says it, and the window says it if it is opened before the bill is read. Every payment also says
  what it is for (`payFor`), so the database refuses one typed on an old amount (BILL_CHANGED). Why: the window kept the old
  amount and said nothing. Example: 50,000 left, Sara's 20,000 saved, the Wi-Fi drops; Omar paid the 50,000 still shown, and
  reservation.paid was 70,000 on a 50,000 bill. Why the amount is emptied:
  the payment is saved and its key forgotten, so what is still typed would
  be saved again with a new key. Example: reservation_transaction.amount 20,000 saved, the read back timed out, the window
  said "no answer" with 20,000 still typed; the next tap saved it again: reservation.paid 40,000 for 20,000 handed over.
  The change choice ("part back", "keep as tip") is cleared with the amount, as after a bill read back; on `BILL_CHANGED`
  / `BILL_ALREADY_PAID` both the typed amount and the change choice are cleared so a second tap (cash, card, transfer or
  another currency) never charges the old amount or tips the larger extra without asking. Why: left chosen, the next payment
  was saved with it and nobody was asked. Example: "5,000 back" stayed; the next customer handed 40,000 for 30,000, and
  5,000 change and a 5,000 tip were saved while 10,000 was handed back.
- After a save fails, its fields freeze (FREEZE RULE, owner, 2026-12-16; sql/RULES.md): "Try again"
  sends the exact same request with the same key, and the fields cannot be changed. A failed Send
  freezes the dishes under "Not sent yet" the same way; Clear cancels and starts fresh with a new
  key. Why: the key does not carry the typed values, so a value changed after a lost reply and
  retried was answered with the first try's result: the screen said "saved" and the change was
  never saved.
  Each thing freezes only for its own failed save (2026-12-18, `bill.freeze.test.ts`): a failed Send
  freezes the dishes (their − and + fade, Clear shows) and never a window; a window's failed save
  freezes that window only, and leaving it (Close, or Back to the phone's bill) cancels it. Why: a
  failed Send froze every window. Example: Send failed on table 5 with 40,000 left; Take payment
  opened locked on Cash and 40,000, so the guest's 25,000 card payment could not be taken, and on a
  phone Clear was locked too.
  Only when no answer came (owner, 2026-12-18; RequestKeys.failed, apps/staff/app/request-key.test.ts): a refusal from the
  database saved nothing, so its fields stay open and the next tap gets a new key. Why: the window asked to change what it
  had locked. Example: a refused Send locked the dishes its message asked to change.
- A key is kept until its action is saved, also when its window is closed and opened again, and after any failed try the
  bill is read again (2026-12-11, `bill.pay-again.test.ts`). Why: opening Pay made a new key, and the window still showed
  what was left before. Example: reservation.final_total 50,000; reservation_transaction.amount 20,000 is saved but its
  reply is lost; the cashier closed Pay, opened it, saw 50,000 left and saved 20,000 again: reservation.paid 40,000 for
  20,000 handed over, and the table paid 30,000 for a 50,000 bill. Now the second Save sends the same key and saves nothing.

## Each device
- Large screen and tablet: the menu fills the page, the bill is a fixed 340px column beside it split by a hairline;
  each scrolls inside itself, the page never scrolls.
- Phone: Floor, Print, the QR and `?` on the top row and the large title under it (owner, 2026-12-08: a page opened
  from another keeps Back on that row, so "Table 15" never breaks onto two lines beside four buttons), the sections as chips, the dishes in two columns; a floating bar
  shows the total and what is not sent yet ("tap to see the bill") and Send to kitchen; once nothing waits, Send becomes
  **Close bill**, as on the large screen (owner, 2026-12-07: a greyed-out Send made the waiter open the sheet to close). Tapping it opens the bill as a
  sheet; a window opened from the sheet has Back ("Bill") and returns to the sheet when done.
  At the top of the sheet: **Wants bill** (the waiter marks the table, or takes the mark off; it ends by itself once the
  bill is paid, set_bill_request) and, for a bill at a table, **Move** (a window with the free tables; a tap moves the
  bill there with everything on it, move_bill). Why here: on the phone a tap on a table opens its bill, so the Floor's
  details column, where a tablet and a large screen have them, does not exist.

## Answers
BILL_CLOSED, PRODUCT_UNAVAILABLE, PRICE_MISSING, INSUFFICIENT_STOCK, INVALID_VALUE, NEGATIVE_VALUE,
LINE_ALREADY_CANCELLED, PRODUCT_REMOVED (an item of a stock product removed since can't be cancelled: REMOVED PRODUCT RULE, 0346), CHANGE_NEEDS_CASH, INSUFFICIENT_FUNDS (too little cash in the change currency's drawer: choose another
currency or put cash in), TIPS_EXCEEDED (cancelling a tip already handed to staff), RATE_MISSING, ALREADY_CANCELLED, ALREADY_A_REVERSAL, CHANGE_LINKED, BILL_UNPAID, PAID_TOO_MUCH, BILL_ALREADY_PAID,
ORDER_NOT_READY, NOTE_REQUIRED, CUSTOMER_INACTIVE, DEBT_ALREADY_PAID, CUSTOMER_REMOVED, CASH_BACK_TOO_BIG, NOT_FOUND, NO_BILL_PRINTER, CURRENCY_INACTIVE (a cancel that would put money back into a currency the owner turned off: "turn it on again in Settings", CURRENCY OFF RULE, 0269; why: the money landed where "Take out" could not reach it), plus the page's own checks before
sending (BILL_MISSING, AMOUNT_REQUIRED, CUSTOMER_REQUIRED, NAME_REQUIRED, CUSTOMER_NAME_TAKEN, CART_EMPTY, PERCENT_INVALID: a percent above 100; it may have decimals, 12.5 is 12.5%, since the database keeps it as a number with 3 decimals: MONEY IS A NUMBER RULE) and the shared
ones (NO_PERMISSION, SUBSCRIPTION_EXPIRED, STAFF_INACTIVE, TIMEOUT, OFFLINE); anything else UNKNOWN.
A bill that cannot be read is said once, in the menu's place, on every screen (2026-12-10): no bill chosen (BILL_MISSING)
offers **Back to the floor**, any other cause **Try again**; the bill column and the phone's bar step aside, and the menu is
not shown. Why: the menu is read only for an open bill, so its placeholders pulsed forever, and on a phone, which has no
bill column, they were all the waiter saw; on a large screen the message ran 79px under the screen.
