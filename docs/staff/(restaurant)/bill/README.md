# Bill (`apps/staff/app/(restaurant)/bill/`)

What it is for: one table's or takeaway order's bill (`/bill/?id=12`, opened from the Floor): what was sent to the
kitchen, what was paid, what is left, and closing it.

- Who sees it: restaurant staff; sending needs `take_orders`, payments and closing their own permissions (the database
  refuses otherwise: NO_PERMISSION).
- Data: `shared/services/bills.ts` (`bill`, `send`, `cancelLine`, `setDiscount`, `removeDiscount`, `pay`, `cancelMoney`,
  `close`, `watch`), `menu.ts` (`load`, for the dish picker), `customers.ts` (`list`, `findOrAdd`, for a debt).
  Reads `reservation`, `reservation_order`, `reservation_transaction`, `reservation_discount`, `currency`; writes only
  through send_order, cancel_order_line, set_discount, remove_discount, record_payment, cancel_transaction, close_bill,
  find_or_create_business_customer. Live: a change on another tablet refreshes the bill (Realtime).
- The id is read in the browser (the staff app is plain files: no path part per bill, CLAUDE.md section 2).

## What staff see and do
- **Top bar:** Back to the floor, then the total, what was paid and what is left as small grey tiles (large screen,
  tablet; the phone shows the totals under the large title and has the Floor tab).
- **Items:** each line with how many, its note, Cooking or Ready, and its amount; the discount under them. Tapping a line
  opens its window: **Cancel, not made** (stock goes back) or **Cancel, wasted** (stays used), with the warning that it
  cannot be undone.
- **Add items** (window, wide): the sections as pills, a search, the dishes as cards (tap = one more; the count shows
  on the card), and beside them the order with − / + and a note for each, its total, and **Send to kitchen**. Prices
  come from the menu: the page never sends a price (MINIMUM INPUT RULE).
- **Discount** (window): percent or amount, the total before and after in view; Remove.
- **Take payment** (window): paid by (cash, card, transfer), the number pad (`AmountPad`) with the currency beside the
  amount (tap to switch), "Exactly …" to fill what is left, and the change to give back for cash in the base currency.
- **Money:** every payment, debt or write-off; a cancelled one stays, struck through. Tapping one opens **Cancel
  payment** (a reason, a warning).
- **Close bill** (window): when nothing is left, one tap. Otherwise how the rest is settled: pay now (the payment fields),
  on debt (choose a customer by name or phone, or add a new one), or write off (a reason is required). After closing,
  the floor opens.
- Every add, payment and close carries a request key: a double tap or "Try again" saves it once.

## Each device
- Large screen and tablet: Items and Money side by side (3 : 2), each scrolling inside itself, each folding to a slim
  strip; the payment and close windows put their choices beside the pad.
- Phone: Items over Money; Discount small in the Items title bar; Pay, Close and Add in one row under the thumb;
  every window is a sheet, measured to fit a 390×844 phone in every state with no scroll.

## Answers
BILL_CLOSED, PRODUCT_UNAVAILABLE, PRICE_MISSING, INSUFFICIENT_STOCK, INVALID_VALUE, NEGATIVE_VALUE,
LINE_ALREADY_CANCELLED, CHANGE_NEEDS_CASH, RATE_MISSING, ALREADY_CANCELLED, ALREADY_A_REVERSAL, CHANGE_LINKED, BILL_UNPAID,
ORDER_NOT_READY, NOTE_REQUIRED, CUSTOMER_INACTIVE, CASH_BACK_TOO_BIG, NOT_FOUND, plus the page's own checks before
sending (BILL_MISSING, AMOUNT_REQUIRED, CUSTOMER_REQUIRED, NAME_REQUIRED, CART_EMPTY, PERCENT_INVALID: a percent is a whole number, since the database keeps it as bigint) and the shared
ones (NO_PERMISSION, SUBSCRIPTION_EXPIRED, STAFF_INACTIVE, TIMEOUT, OFFLINE); anything else UNKNOWN.

## Known limit
The change is worked out only for cash in the base currency: the page has no exchange rate. Paid in another currency,
the cashier types what they keep (the hint shows what is left in the base currency).
