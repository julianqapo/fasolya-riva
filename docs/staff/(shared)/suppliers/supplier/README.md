# Supplier (`apps/staff/app/(shared)/suppliers/supplier/`)

What it is for: one supplier, opened from [Suppliers](../README.md) (`/suppliers/supplier/?id=12`): what you owe them, which
invoices are late, and each invoice with its products, discount, payments and due day (owner, 2026-12-14). Every business
type uses it.

- Who sees it: as Suppliers; the money (totals, what is paid, left and overdue) only for the money permissions (FINANCE READ
  RULE: list_supplier_invoices needs view_reports, receive_stock, pay_suppliers or cancel_supplier_payment).
- Data: `shared/services/suppliers.ts` (`supplier`, `invoicePage`, `invoice`, `currencies`, `stockProducts`, `updateSupplier`,
  `addInvoice`, `setDueDate`, `receive`, `pay`, `cancelMoney`, `setDiscount`, `removeDiscount`): reads `supplier`,
  `business_supplier_summary`, list_supplier_invoices, `invoice`, `invoice_discount`, `product_finish`, `invoice_transaction`;
  writes only through update_supplier, create_invoice, set_invoice_due_date, receive_stock (source purchase),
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
  date; Total, Paid and Left to pay; its **due day** row ("Due 12 Jan · 3 days late", or "No due day"; a tap opens its
  window); the products received (how many, unit, expiry, the paper's total); the discount and the total before it; the
  money rows (a cancelled one struck through; a tap cancels it); **Discount**, **Pay** and **Receive stock** under it.
- **Windows** (ADD AND CHANGE IN A WINDOW): the supplier (name, email, active, remove: the same window as Suppliers');
  a new invoice (its currency, and its due day if the paper gives one; Receive stock opens right after); the due day (Save;
  Clear takes it off); receive stock; pay (payment, refund or write-off); cancel a money row; the discount. They open from
  the page, so none has Back (CLEAR HEADERS: Back is for a window opened from a window).
- A due day outside 2000 to 2199 is said before it is sent (DUE_DATE_INVALID); the table refuses it too
  (invoice_due_date_range).
- Every add, payment, cancel and discount removal carries a request key; "Try again" saves it once (REQUEST KEY RULE).
- **What is shown is what was read for it** (`useRecord`): the supplier with its id, the invoice beside them with its own id;
  a switched filter or sort shows its placeholders until its own rows come, and starts from its own first invoice.
- **After a save** the supplier, the invoices (as many as were on screen) and the open invoice are read again.
- **Remove** leaves the page for Suppliers only once the database saved it; refused while money is open with the supplier
  (REMOVED SUPPLIER RULE), with the amount when this login sees money.
- A wrong or old link (`?id=` missing, or a supplier removed) shows "This supplier can't be found" with the way back.

## Each device
- Large screen: the cards, the filter and the table beside a 360px column for the invoice, each scrolling inside itself.
- Tablet: the same, the invoices as a touch-sized list with its sort, the invoice beside them.
- Phone: Back and Edit on the title's row; the cards (two by two), the filter, the legend and the invoices in one list that
  scrolls inside itself, New invoice in the action bar; a tap slides the invoice in as its own screen with Back, and
  Discount, Pay and Receive stock in the action bar.

## Answers
SUPPLIER_MISSING, DUE_DATE_INVALID, INVALID_VALUE, NOT_FOUND, RATE_MISSING, PRODUCT_IS_PREPARED, NEGATIVE_VALUE, OVERPAY,
REFUND_TOO_BIG, INSUFFICIENT_FUNDS, ALREADY_CANCELLED, ALREADY_A_REVERSAL, SUPPLIER_OWED, SUPPLIER_OWES_US, SUPPLIER_REMOVED,
CURRENCY_INACTIVE, EMAIL_TAKEN, NAME_REQUIRED, AMOUNT_REQUIRED, QUANTITY_REQUIRED, PRODUCT_REQUIRED, PERCENT_INVALID, plus the
shared ones; anything else UNKNOWN.

## Known limits
Dates show in the business's own time zone; a due day is a day, shown as written. A return to the supplier is done from the
stock page (record_return_to_supplier works on a batch).
