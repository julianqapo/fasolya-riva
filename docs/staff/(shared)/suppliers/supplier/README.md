# Supplier (`apps/staff/app/(shared)/suppliers/supplier/`)

What it is for: one supplier, opened from [Suppliers](../README.md) (`/suppliers/supplier/?id=12`): what you owe them, which
invoices are late, and each invoice with its products, discount, payments and due day (owner, 2026-12-14). Every business
type uses it.

- Who sees it: as Suppliers; the money (totals, what is paid, left and overdue) only for the money permissions (FINANCE READ
  RULE: list_supplier_invoices needs view_reports, receive_stock, pay_suppliers or cancel_supplier_payment).
- Data: `shared/services/suppliers.ts` (`supplier`, `invoicePage`, `invoice`, `currencies`, `stockProducts`, `updateSupplier`,
  `addInvoiceWithStock`, `receiveLines`, `setDueDate`, `pay`, `cancelMoney`, `setDiscount`, `removeDiscount`; `menu.sections`
  for a new product's section): reads `supplier`,
  `business_supplier_summary`, list_supplier_invoices, `invoice`, `invoice_discount`, `product_finish`, `invoice_transaction`;
  writes only through update_supplier, create_invoice_with_stock, receive_stock_lines (INVOICE LINES RULE), set_invoice_due_date,
  record_invoice_payment, cancel_invoice_transaction, set_discount, remove_discount.

## What staff see and do
- **The top bar:** Back to Suppliers, the supplier's name with their email under it; **Edit** and **New invoice** at its end.
- **Four cards** at the top, all invoices together in the base currency: **You owe** (and how many are not paid; "They owe
  you …" when the supplier owes money back), **Overdue** (raspberry once anything is late, with how many), **Bought** and
  **Paid**. Why: the owner sees at a glance how much is owed and how much of it is late (owner, 2026-12-14).
- **The filter:** All, Overdue, Not paid, Paid, each with its count from the database.
- **The colours** (owner, 2026-12-14: "easy to know which one is which"): an overdue invoice is raspberry (the highlight
  colour, never the orange of a button), a paid one green, the rest plain; the legend under the invoices says so, as the
  Floor's legend says what each table's colour means. Overdue means not paid and its due day is before the business's
  today (fn_business_today, its own time zone); due today is not late yet; an invoice with no due day is never overdue.
- **The invoices (large screen):** the shared Table: Invoice, Date, Due, Total, Paid, Left, Status; every heading sorts, the
  newest first at the start; 50 at a time with "50 of 80 invoices". The database filters, sorts, counts and pages them
  (list_supplier_invoices, TABLE READ RULE); money columns sort by their value in the base currency, an empty due day last.
  Why the database: sorting only the 50 loaded would show the most overdue of those 50 as the most overdue.
- **The invoice beside them** (the first one until one is tapped): its state ("Overdue 13 days", "Not paid", "Paid") and
  date (the supplier's name is not repeated: the top bar already says it; owner, 2026-12-14: "we are losing space"); Total,
  Paid and Left to pay; its **due day** row ("Due 12 Jan · 3 days late", or "No due day"; a tap opens its window); the
  products bought as one compact list, a hairline between rows (owner, 2026-12-14: "as a list so it does not take time"):
  each with the paper's total, how many at what each ("10 kg × 2,000"), how many are still in stock, its expiry and the
  barcode on its box; the discount and the total before it; the
  money rows (a cancelled one struck through; a tap cancels it); **Discount**, **Pay** and **Receive stock** under it.
- **Windows** (ADD AND CHANGE IN A WINDOW): the supplier (name, email, active, remove: the same window as Suppliers');
  a new invoice: the whole paper in one window (owner, 2026-12-14: "it should show the entire thing all in one modal"):
  its currency and due day, then one field that finds a product by its name or its barcode (a scanner gun types the code
  and Enter there), **Scan** (the camera), **New product** (a name, a menu section and a unit, Piece, Kilogram or Litre only, UNIT RULE, 0366; needs manage_menu), and one
  card per line: how many, the total on the paper, the expiry and the barcode (its own scan inside the field). A scanned
  code that a product has adds that product; an unknown one waits for the product it belongs to ("No product has code …"),
  then is saved on it. **Save invoice** saves the invoice and every line in one go, or nothing (create_invoice_with_stock):
  the line with a problem is marked and named. **Receive stock** opens the same lines for an invoice already open
  (receive_stock_lines), for what was left off. The due day (Save; Clear takes it off); pay (payment, refund or write-off); cancel a money row; the discount. They open from
  the page, so none has Back (CLEAR HEADERS: Back is for a window opened from a window).
- A due day outside 2000 to 2199 is said before it is sent (DUE_DATE_INVALID); the table refuses it too
  (invoice_due_date_range).
- Every add, payment, cancel and discount removal carries a request key; "Try again" saves it once (REQUEST KEY RULE).
  Each action has its own key (one per supplier for a new invoice; one per invoice for its stock, its money and its discount's removal; one per payment for its
  cancel); a save forgets only its own
  (2026-12-15, request-key.test.ts). Why: one key for the whole page was cleared by any other save. Example: 50 boxes
  (product_finish.quantity) are saved on invoice 12, the reply lost; its due day is changed, and the 50 saved again made 100 in
  stock and the invoice twice as high.
  What stays (the rule's own cost): the same action on the same thing with the same values, right after a lost reply, is taken as
  its Try again while its window stays open; once that window was closed, the page says so (below).
- A key kept through a closed window is said, never answered "saved" in silence (owner, 2026-12-15; RequestKeys in
  shared/services/request-key.ts, guarded by apps/staff/app/request-key.test.ts): the database answers such a key with the
  first try's result, whether this tap is that retry or a new action with the same values. So the window stays open with
  "Saved as one with your earlier try, whose answer was lost. Is this another one? Tap the button again." (SAVED_WITH_EARLIER),
  and the next tap is a new action with a new key. Why: the second of two equal actions was lost while the screen said it
  was saved. Example: 100,000 paid on invoice 12 (invoice.amount_paid) at noon, its reply lost and the window closed; 100,000 more paid in the evening was answered "Paid" and saved nothing, and the same weekly delivery typed again a week later was lost the same way.
- After a save fails, its fields freeze (FREEZE RULE, owner, 2026-12-16; sql/RULES.md): "Try again"
  sends the exact same request with the same key, and the fields cannot be changed. To change
  anything, staff close the window (cancel) and start fresh with a new key. Why: the key does not
  carry the typed values, so a value changed after a lost reply and retried was answered with the
  first try's result: the screen said "saved" and the change was never saved.
  Only when no answer came (owner, 2026-12-18; RequestKeys.failed, apps/staff/app/request-key.test.ts): a refusal from the
  database saved nothing, so its fields stay open and the next tap gets a new key. Why: the window asked to change what it
  had locked. Example: a refused payment or invoice locked the fields its message said to change.
- **What is shown is what was read for it** (`useRecord`): the supplier with its id, the invoice beside them with its own id;
  a switched filter or sort shows its placeholders until its own rows come, and starts from its own first invoice.
- **After a save** the supplier, the invoices (as many as were on screen) and the open invoice are read again.
- **Remove** leaves the page for Suppliers only once the database saved it; refused while money is open with the supplier
  (REMOVED SUPPLIER RULE), with the amount when this login sees money.
- A wrong or old link (`?id=` missing, or a supplier removed) shows "This supplier can't be found" with the way back.

## Each device
- Large screen: the cards, the filter and the table beside the invoice's column (360 to 480px, 38% of the page), each
  scrolling inside itself. The paper window is the wide window (760px), its lines four fields to a row.
- The camera reads barcodes with zxing (`barcode-detector`); its program (`zxing_reader.wasm`) is served from the app's own
  files, never from the internet, so a shop PC with no internet still reads codes. Why: the library fetches it from a
  public address by default, and a hybrid shop in an outage could not scan. On a plain http page (the emergency page) the
  browser gives no camera: the window says so, and the code is typed or scanned with a scanner gun.
- Tablet: the same, the invoices as a touch-sized list with its sort, the invoice beside them.
- Phone: Back and Edit on the title's row; the cards (two by two), the filter, the legend and the invoices in one list that
  scrolls inside itself, New invoice in the action bar; a tap slides the invoice in as its own screen with Back, and
  Discount, Pay and Receive stock in the action bar.

## Answers
SUPPLIER_MISSING, DUE_DATE_INVALID, INVALID_VALUE, NOT_FOUND, RATE_MISSING, PRODUCT_IS_PREPARED, NEGATIVE_VALUE, OVERPAY,
REFUND_TOO_BIG, INSUFFICIENT_FUNDS, ALREADY_CANCELLED, ALREADY_A_REVERSAL, SUPPLIER_OWED, SUPPLIER_OWES_US, SUPPLIER_REMOVED,
CURRENCY_INACTIVE, EMAIL_TAKEN, NAME_REQUIRED, AMOUNT_REQUIRED, QUANTITY_REQUIRED, PERCENT_INVALID, LINES_REQUIRED,
PRODUCT_NAME_REQUIRED (a new product's name; the database's NAME_REQUIRED there is said this way), SECTION_REQUIRED,
EXPIRY_INVALID, BARCODE_INVALID, BARCODE_TAKEN, PRODUCT_HAS_BARCODE, CAMERA_BLOCKED, NO_PERMISSION, plus the
shared ones; anything else UNKNOWN.

## Known limits
Dates show in the business's own time zone; a due day is a day, shown as written. A return to the supplier is done from the
stock page (record_return_to_supplier works on a batch).
