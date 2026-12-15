# Inventory service (`shared/services/inventory.ts`)

What it is for: what the Inventory page needs from the database, as one interface (`InventoryDb`).

- Reads: `list` (the Inventory table) asks list_stock for one page of 50, sorted, filtered, searched and counted by the
  database (TABLE READ RULE). `load` (the
  Dashboard's counts only) reads the products kept in stock with item_left and their menu section, and every batch that
  still holds some; from those `summary` works out each product's line (the bar, how many live batches, the soonest expiry, cost each and value
  in the base currency; `isLow` under a quarter: a display rule only). A product's batches (newest first, with their
  invoice's currency, also one turned off later, and supplier's name) and its stock outs other than sales, as many of each as the screen asks
  (`product(id, want)`, 50 of each at first, `DETAIL_PAGE`) with how many there are: the batches from their table, 100 a
  read, and their count; the stock outs from `list_stock_outs`, 50 a page, each saying whether it was cancelled (the rows
  that cancel one are not listed; 2026-12-11, before: every one at once). The batches' costs only through
  read_costs('batch', ids), one read per 100 batches (COST READ RULE; a login without the right gets none and the stock
  still shows).
- `pickedGone`: the product open on the page is no longer in the list it holds (its last unit taken out under "In
  stock", a new filter or search), so the page closes it (owner, 2026-12-08; same test file). Why: a phone showed "Pick a
  product" with no Back.
- Writes, only through the database functions: `produce` (receive_stock, source production, no invoice), `loss` (one of
  record_damage, record_write_off, record_consumption, record_return_to_supplier: the batch staff chose, how many, a
  note), `cancelMovement` (cancel_movement), `correct` (correct_batch: the right quantity and the paper's total),
  `removeBatch` (delete_unused_batch).
- `supabase/inventory.ts`, tested on real rows in `supabase/inventory.int.test.ts` on the development copy of the cloud
  database (NO DUMMY DATA RULE): Riva's owner makes a batch in-house, records each kind of loss and cancels one, the waiter
  sells some, and the owner corrects the batch; the database answers INSUFFICIENT_STOCK, a return only from a bought batch,
  MOVEMENT_LINKED for a sale, BATCH_TOO_SMALL, BATCH_HAS_MOVEMENTS, and a request key counted once. Its last test records
  a loss on the development shop PC too. The bar's sums (`summary`, `isLow`) are in `inventory.test.ts`.
