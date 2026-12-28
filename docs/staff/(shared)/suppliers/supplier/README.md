# Supplier (`apps/staff/app/(shared)/suppliers/supplier/`)

What it is for: one supplier, opened from [Suppliers](../README.md) (`/suppliers/supplier/?id=12`): what you owe them, which
invoices are late, and each invoice with its products, discount, payments and due day (owner, 2026-12-14). Every business
type uses it.

- Who sees it: as Suppliers; the money (totals, what is paid, left and overdue) only for the money permissions (FINANCE READ
  RULE: list_supplier_invoices needs view_reports, receive_stock, pay_suppliers or cancel_supplier_payment).
- Data: `shared/services/suppliers.ts` (`supplier`, `invoicePage`, `invoice`, `currencies`, `stockProducts`, `updateSupplier`,
  `addInvoiceWithStock`, `receiveLines`, `setDueDate`, `pay`, `cancelMoney`, `setDiscount`, `removeDiscount`; `menu.sections`
  for a new product's section; `inventory.correct`, `loss`, `removeBatch`, `cancelMovement` for an invoice's lines): reads `supplier`,
  `business_supplier_summary`, list_supplier_invoices, `invoice`, `invoice_discount`, `product_finish`, `product_finish_movement`
  (a line's returns, and whether anything ever left a full line), `invoice_transaction`;
  writes only through update_supplier, create_invoice_with_stock, receive_stock_lines (INVOICE LINES RULE), set_invoice_due_date,
  record_invoice_payment, cancel_invoice_transaction, set_discount, remove_discount, and for a line correct_batch,
  record_return_to_supplier, delete_unused_batch, cancel_movement.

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
  barcode on its box, and under it what was returned from it ("Returned 2 kg", a tap cancels it); the discount and the total
  before it; the
  money rows (a cancelled one struck through; a tap cancels it); **Discount**, **Pay** and **Receive stock** under it.
- **One line of the invoice (owner, 2026-12-19: everything about an invoice is done from its invoice):** a tap on a line
  opens its window: Bought, Total, In stock and Expiry, and **Delete**, **Correct** and **Return**. Each opens its own window with
  Back to the line: Correct (the right quantity, expiry date and the paper's total on the pad: correct_batch, receive_stock); Return (how
  many went back to the supplier: record_return_to_supplier, stock_loss; the invoice goes down by what they cost); Delete (a
  line saved by mistake: delete_unused_batch, receive_stock). Why here: the invoice was entered on this page, so staff look
  for its fixes here. Example: 10 kg of rice on invoice 12 should have been 8; staff open invoice 12, tap the rice line,
  Correct. Before, the fix was on Inventory, under the product's batch, where nobody looked for it.
  - Delete is faded once anything ever left the line, even a stock out cancelled since, and the window says why: the
    database refuses it then (BATCH_HAS_MOVEMENTS). Example: 2 of 10 kg damaged, then cancelled: 10 of 10 again, but used.
  - Return is faded when nothing of the line is in stock. A return's row and its cancel need stock_loss.
  - Each window saves on the line it was opened for and shows the line as the invoice reads it now (after every save or
    refusal). A return and its cancel carry a request key; Correct and Delete send none (running them twice changes nothing
    more), and Delete answered "not found" is a delete: its first try's reply was lost, or another tablet deleted it.
  - OVERPAY on a line means the invoice is already paid more than it would come to: "Record the supplier's refund on the
    invoice first" (INVOICE PAID ABOVE TOTAL RULE), never the payment's "more than the invoice needs".
  - Every batch comes on an invoice (STOCK FROM AN INVOICE RULE, 0371), so this is the one place a batch is corrected or
    deleted.
- **Windows** (ADD AND CHANGE IN A WINDOW): the supplier (name, email, active, remove: the same window as Suppliers');
  a new invoice: the whole paper in one window (owner, 2026-12-14: "it should show the entire thing all in one modal"):
  its currency and due day, then one field that finds a product by its name or its barcode (a scanner gun types the code
  and Enter there), **Scan** (the camera), **New product** (a name, a menu section and a unit, Piece, Kilogram or Litre only, UNIT RULE, 0366; needs manage_menu), and one
  card per line: how many, the total on the paper, the expiry and the barcode (its own scan inside the field). A scanned
  code that a product has adds that product; an unknown one waits for the product it belongs to ("No product has code …"),
  then is saved on it. The same new product on two lines (the same name, section and unit, capitals and outer spaces
  aside) is saved as one product with two batches, and its code may be on both lines (fn_receive_lines, 0374;
  supplier.paper.test.ts). Why: a line holds one expiry, so a new product that comes with two expiry dates needs two
  lines. Example: new "Basmati rice", 10 kg for March and 10 kg for June, used to become two products of 10 kg each.
  **Save invoice** saves the invoice and every line in one go, or nothing (create_invoice_with_stock):
  the line with a problem is marked and named. **Receive stock** opens the same lines for an invoice already open
  (receive_stock_lines), for what was left off. The due day (Save; Clear takes it off); pay (payment, refund or write-off); cancel a money row; the discount. They open from
  the page, so none has Back (CLEAR HEADERS: Back is for a window opened from a window); a line's Correct, Return and Delete
  open from its window, so they have Back to it.
  Every window of the invoice keeps that invoice picked when it opens, as a tap on it does (`pinsInvoice`, 2026-12-23).
  Why: shown only as "the first one", it changed under the open window when the list was read again. Example: filter Open,
  invoice 12 paid in full, the answer lost; the re-read list dropped it and "Try again" recorded the payment on invoice 15.
- A due day outside 2000 to 2199 is said before it is sent (DUE_DATE_INVALID); the table refuses it too
  (invoice_due_date_range). An expiry date outside 2000 to 2199 is likewise refused before sending (EXPIRY_INVALID) and
  by the database (fn_product_finish_expiry_range, 0446).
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
- A scan is taken only when it is read reliably (owner, 2026-12-20): the camera is asked for an HD picture (1920×1080 where
  it has it, else its best) and to keep focusing where it can; zxing takes a line barcode only when two lines across it
  agree; and the window takes a code only once two pictures in a row read the same one (`twoReads`, supplier.paper.ts,
  tested). Why: a small code read on a 640×480 picture is often not read at all, and one blurry picture can misread a label
  with no check digit (Code 39, ITF, Codabar). Example: a misread ITF code saved on a new product, and every later scan of
  the real label finds no product.
- Tablet: the same, the invoices as a touch-sized list with its sort, the invoice beside them.
- Phone: Back and Edit on the title's row; the cards (two by two), the filter, the legend and the invoices in one list that
  scrolls inside itself, New invoice in the action bar; a tap slides the invoice in as its own screen with Back, and
  Discount, Pay and Receive stock in the action bar. A line's windows are sheets, as every window on the phone.

## Answers
SUPPLIER_MISSING, DUE_DATE_INVALID, INVALID_VALUE, NOT_FOUND, RATE_MISSING, PRODUCT_IS_PREPARED, NEGATIVE_VALUE, OVERPAY,
REFUND_TOO_BIG, INSUFFICIENT_FUNDS, ALREADY_CANCELLED, ALREADY_A_REVERSAL, SUPPLIER_OWED, SUPPLIER_OWES_US, SUPPLIER_REMOVED,
CURRENCY_INACTIVE, EMAIL_TAKEN, NAME_REQUIRED, AMOUNT_REQUIRED, QUANTITY_REQUIRED, PERCENT_INVALID, LINES_REQUIRED,
PRODUCT_NAME_REQUIRED (a new product's name; the database's NAME_REQUIRED there is said this way), SECTION_REQUIRED,
EXPIRY_INVALID, BARCODE_INVALID, BARCODE_TAKEN, PRODUCT_HAS_BARCODE, CAMERA_BLOCKED, NO_PERMISSION, plus the
shared ones; anything else UNKNOWN. For a line (2026-12-19) also INSUFFICIENT_STOCK, BATCH_TOO_SMALL, BATCH_BUSY,
BATCH_HAS_MOVEMENTS, MOVEMENT_LINKED (Inventory's words, saying "this line" for "this batch"), QUANTITY_DECIMALS, QUANTITY_WHOLE, NUMBER_TOO_BIG and
PRODUCT_REMOVED (shared words), and OVERPAY with its own line words. supplier.logic.test.ts follows correct_batch,
record_return_to_supplier, delete_unused_batch, cancel_movement, their helpers and the batch tables' rules, and fails
when one can answer a code the page has no words for.

## Known limits
Dates show in the business's own time zone; a due day is a day, shown as written. A return to the supplier is done on its
invoice's line (record_return_to_supplier works on that line's batch; owner, 2026-12-19, replaced: from the stock page).
