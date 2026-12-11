# Suppliers (`apps/staff/app/(shared)/suppliers/`)

What it is for: who the business buys from, each supplier's invoices, the stock received on an invoice and the money
paid on it, and what is still owed. Every business type uses it.

- Who sees it: staff with `receive_stock` (suppliers, invoices, stock), `pay_suppliers` (money) and
  `cancel_supplier_payment` (cancelling it); the database checks each (NO_PERMISSION).
- Data: `shared/services/suppliers.ts` (`load`, `addSupplier`, `updateSupplier`, `invoices`, `invoice`, `stockProducts`,
  `addInvoice`, `receive`, `pay`, `cancelMoney`, `setDiscount`, `removeDiscount`): reads `supplier`,
  `business_supplier_summary`, `invoice`, `invoice_discount`, `product_finish`, `invoice_transaction`, `product`,
  `currency`; writes only through create_supplier, update_supplier, create_invoice, receive_stock (source purchase),
  record_invoice_payment, cancel_invoice_transaction, set_discount, remove_discount.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **The top bar:** + Supplier at its end, beside the `?`.
- **The table (large screen):** the shared Table (STRICT SCREEN RULES 18): Supplier, Email, Invoices, You owe; tapping
  a heading sorts every supplier by it, with its arrow; 50 at a time; "4 of 4 suppliers · You owe: X" under it. The
  database sorts, searches, counts and pages them (list_suppliers, TABLE READ RULE). Every staff member sees the names
  and emails; Invoices, You owe and the total show, and sort, only for the money permissions (FINANCE READ RULE).
- **The chosen supplier (the detail column, the first until one is tapped):** the email, the name and what you owe them;
  their invoices, newest first, each with its date, Paid or what it still owes, and its total: a tap opens the invoice
  in its window; **Edit** and **New invoice**.
- **The invoice (its window):** total, paid and left; the stock received (how many, unit, expiry, the paper's total); the discount; the
  money rows (a cancelled one stays, struck through); **Discount**, **Pay**, **Receive stock**.
- **Windows** (ADD AND CHANGE IN A WINDOW): a supplier (name, email, active, remove); a new invoice (its currency: today's
  rate is kept for it; with only one currency the window just says which, since there is nothing to choose: owner,
  2026-12-07; the Receive stock window opens right after); receive stock (the products kept in stock to pick
  from, how many, expiry, and the total from the supplier's paper on the number pad: the unit cost is worked out by the
  database, BATCH TOTAL RULE; a list that cannot load shows why and **Try again**, never placeholders that wait forever:
  2026-12-07, a slow database left the window pulsing with no way out); pay (payment, refund or write-off; paid by; the pad with the currency beside the amount
  and "Exactly …"; a note); cancel a money row (a reason, a warning); the discount (a percent, decimals allowed like 12.5, or an amount).
  Receive stock, Pay, a money row and the discount open over the invoice's window, so each has **Back** ("Invoice 7") to it
  (CLEAR HEADERS; owner, 2026-12-07). Why: before, the only way back to the invoice was to close and open it again.
- Every add, payment, cancel and discount removal carries a request key (the removal since 0251); a double tap or "Try again" saves it once. Why the cancels too (0248): a cancel whose reply was lost answered Try again with
  "Already cancelled", so staff could not tell whether it worked; now Try again shows it cancelled.
  Changed and tapped again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved:
  the page reloads to show what was saved, and the next tap gets a new key (REQUEST KEY RULE). Why: with the old list
  still showing, staff would type the same thing again by hand.
  The key is kept until it is saved, also when its window is closed and opened again, and after any failed try the page
  reads again what it shows (2026-12-11, guarded by apps/staff/app/request-key.test.ts). Why: opening a window made a
  new key, so the same thing typed again after a lost reply was saved twice. Example: 100,000 paid to the supplier
  (invoice_transaction.amount), its reply lost; Pay closed and opened again, 100,000 again: invoice.amount_paid went up 200,000.

- **What is shown is what was read for it (owner, 2026-12-09):** the invoices are kept with the supplier they were read for,
  and an invoice's contents with that invoice (`useRecord`, shared/ui/record.ts); anything else shows its
  placeholders until its own answer comes, and an answer older than the newest request is dropped. Why: a slow answer for
  Al-Noor, tapped just before Baghdad Meat, listed Al-Noor's invoices under "Baghdad Meat", and a cashier paid one of them
  believing it was Baghdad Meat's. Each part has its own error and Try again.
- **After a save** the list, then the invoices of the supplier on screen (tapped, the first one shown by itself, or the next
  one after a removal), then the open invoice are read again, keeping what is shown until the new answer comes. Why: only a
  tapped supplier's invoices were read again, so the first supplier's invoice still said "Owes 120,000" after it was paid.
- **Remove** leaves the supplier's screen only once the database saved it. Why: a refused Remove moved the page to another
  supplier behind the window that said why.
- **Remove is refused while money is open with the supplier** (sql/RULES.md: REMOVED SUPPLIER RULE, 0259): "You still owe
  them 400,000 IQD. Pay or write off their invoices first" (SUPPLIER_OWED), or "They still owe you … back. Record their refund
  first" (SUPPLIER_OWES_US). The amount shows only to a login that sees money and only when the total points that way;
  otherwise the same words without it. Why: a removed supplier leaves the list and the "You owe" total, and their invoices
  can no longer be opened, so 400,000 owed to Fresh Farms vanished from every screen. Once removed, their invoices never
  change again (SUPPLIER_REMOVED).
- **A supplier just added** is loaded and opened wherever it sorts. Why: "Zain Dairy" sorted past the 50 loaded, so the page
  kept showing "Abu Ali", and New invoice would have opened for him.
- **Receive stock** reads the products kept in stock again every time it opens, the list held meanwhile. Why: read once, a
  product added in Inventory meanwhile ("Saffron") could not be received until the page was reloaded.

## Each device
- Large screen: the table beside a 340px detail column, each scrolling inside itself; an invoice in a wide window.
- Tablet: the same, touch-sized, the suppliers as one rounded list with its sort and "50 of 80" above it.
- Phone: the list, with + Supplier in the action bar at the bottom (owner, 2026-12-06); why the action bar: the page's main action sits under the thumb on every phone page, as on the Bill; in the band it sat at the top, out of reach, and pushed the list down. a tap slides the supplier in as its own screen with Back; an
  invoice and every other window as a sheet. Every window measured at 390×844 with no scroll.

## Answers
INVALID_VALUE, NOT_FOUND, RATE_MISSING, PRODUCT_IS_PREPARED, NEGATIVE_VALUE, OVERPAY, REFUND_TOO_BIG, INSUFFICIENT_FUNDS,
ALREADY_CANCELLED, ALREADY_A_REVERSAL, SUPPLIER_OWED, SUPPLIER_OWES_US, SUPPLIER_REMOVED (REMOVED SUPPLIER RULE), CURRENCY_INACTIVE (a cancel that would put money back into a currency the owner turned off: "turn it on again in Settings", CURRENCY OFF RULE, 0269; why: the money landed where "Take out" could not reach it), EMAIL_TAKEN (another supplier has this email: its own words since 2026-12-09, it showed "Something went wrong"), and the page's own NAME_REQUIRED, AMOUNT_REQUIRED, QUANTITY_REQUIRED,
PRODUCT_REQUIRED, PERCENT_INVALID, plus the shared ones; anything else UNKNOWN.

## Known limits
Dates show in the business's own time zone (`shared/services/zone.ts`), wherever the device is. A return to the supplier is done
from the stock page (record_return_to_supplier works on a batch).
