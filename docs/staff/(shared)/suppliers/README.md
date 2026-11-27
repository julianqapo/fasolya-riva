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
- **Header band:** All and Owed money as tiles with their counts.
- **Suppliers:** a search; each with their email and what is owed to them (base currency), those owed first.
- **Invoices** of the picked supplier: Edit the supplier, what is owed in all, each invoice with its date, total and
  what is left; **New invoice**.
- **Invoice:** total, paid and left; the stock received (how many, unit, expiry, the paper's total); the discount; the
  money rows (a cancelled one stays, struck through); **Discount**, **Pay**, **Receive stock**.
- **Windows** (ADD AND CHANGE IN A WINDOW): a supplier (name, email, active, remove); a new invoice (its currency: today's
  rate is kept for it; the Receive stock window opens right after); receive stock (the products kept in stock to pick
  from, how many, expiry, and the total from the supplier's paper on the number pad: the unit cost is worked out by the
  database, BATCH TOTAL RULE); pay (payment, refund or write-off; paid by; the pad with the currency beside the amount
  and "Exactly …"; a note); cancel a money row (a reason, a warning); the discount (a whole percent or an amount).
- Every add and payment carries a request key; a double tap or "Try again" saves it once.

## Each device
- Large screen: suppliers, invoices and the invoice side by side (2 : 2 : 3); each scrolls inside itself and folds to
  a strip.
- Tablet: the suppliers over their invoices beside the invoice (1 : 1).
- Phone: one level at a time with the whole screen (suppliers → invoices → invoice), Back in the title bar, each level
  sliding in; the product to receive is a dropdown so the sheet fits. Every window measured at 390×844 with no scroll.

## Answers
INVALID_VALUE, NOT_FOUND, RATE_MISSING, PRODUCT_IS_PREPARED, NEGATIVE_VALUE, OVERPAY, REFUND_TOO_BIG, INSUFFICIENT_FUNDS,
ALREADY_CANCELLED, ALREADY_A_REVERSAL, and the page's own NAME_REQUIRED, AMOUNT_REQUIRED, QUANTITY_REQUIRED,
PRODUCT_REQUIRED, PERCENT_INVALID, plus the shared ones; anything else UNKNOWN.

## Known limits
Dates show in the device's time zone (the session does not carry the business's yet). A return to the supplier is done
from the stock page (record_return_to_supplier works on a batch).
