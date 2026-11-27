# Inventory (`apps/staff/app/(shared)/inventory/`)

What it is for: how much of each product kept in stock is left, batch by batch, and recording what leaves stock other
than by sale. Every business type uses it.

- Who sees it: staff; stock out and cancelling it need `stock_loss`, correcting, deleting and making a batch
  `receive_stock`; costs show only to the owner, `view_reports` or `receive_stock` (read_costs). The database checks each.
- Data: `shared/services/inventory.ts` (`load`, `product`, `produce`, `loss`, `cancelMovement`, `correct`, `removeBatch`):
  reads `product` (item_left), `product_finish`, `product_finish_movement` (sales left out), `currency`; costs only through
  read_costs (COST READ RULE); writes only through receive_stock (source production), record_damage, record_write_off,
  record_consumption, record_return_to_supplier, cancel_movement, correct_batch, delete_unused_batch.

## What staff see and do
- **Header band:** All, In stock and Out as tiles with their counts.
- **Products:** a search; each with its unit and what is left (orange when run out).
- **Batches** of the picked product, newest first: bought on invoice N (its number, the same one Suppliers shows) or made here, the date, the expiry, what is left
  of how many, as a bar that shrinks, the cost of one unit (base currency), and **Delete** (only an untouched batch),
  **Correct**, **Stock out**. Under them the stock outs recorded (a cancelled one stays, struck through).
- **Windows** (ADD AND CHANGE IN A WINDOW): stock out (why: damaged, expired, used, or returned for a bought batch;
  how many; a note), correct (the right quantity and the paper's total on the number pad, with the warning that the
  cost of what was sold changes too: BATCH CORRECTION RULE), delete (a warning), cancel a stock out (the units go
  back), made here (how many, expiry, what it cost on the pad).
- Staff choose the batch they found the units in (never the oldest by itself: only they know). Every stock out and
  batch made carries a request key.

## Each device
Large screen: products beside the batches (2 : 3); tablet: 1 : 1; each part scrolls inside itself and folds to a strip.
Phone: the products, then the product with Back, each level sliding in, Made here in the bar under the thumb. Every
window measured at 390×844 with no scroll.

## Answers
NOT_FOUND, NEGATIVE_VALUE, INSUFFICIENT_STOCK, INVALID_VALUE, ALREADY_CANCELLED, ALREADY_A_REVERSAL, MOVEMENT_LINKED,
BATCH_TOO_SMALL, BATCH_BUSY, OVERPAY, BATCH_HAS_MOVEMENTS, PRODUCT_IS_PREPARED, and the page's own QUANTITY_REQUIRED,
AMOUNT_REQUIRED, plus the shared ones; anything else UNKNOWN.
