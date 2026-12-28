# Inventory service (`shared/services/inventory.ts`)

What it is for: what the Inventory page needs from the database, as one interface (`InventoryDb`).

- Reads: `list` (the Inventory table) asks list_stock for one page of 50, sorted, filtered, searched and counted by the
  database (TABLE READ RULE).
  `isLow`: at or below `lowLimit`, the number set for it (LOW STOCK RULE, 0353), the same test as the `low` filter. A product's batches (live batches first — expired and soonest-expiring first, matching FEFO and sql/RULES.md `record_write_off` — then depleted batches newest first, with their
  invoice's currency, also one turned off later, and supplier's name) and its stock outs other than sales, as many of each as the screen asks
  (`product(id, want)`, 50 of each at first, `DETAIL_PAGE`) with how many there are: the batches from their table, 100 a
  read, and their count; the stock outs from `list_stock_outs`, 50 a page, each saying whether it was cancelled (the rows
  that cancel one are not listed; 2026-12-11, before: every one at once). The batches' costs only through
  read_costs('batch', ids), one read per 100 batches (COST READ RULE; a login without the right gets none and the stock
  still shows).
- `pickedGone`: the product open on the page is no longer in the list it holds (its last unit taken out under "In
  stock", a new filter or search), so the page closes it (owner, 2026-12-08; same test file). Why: a phone showed "Pick a
  product" with no Back.
- `setLowLimit` (set_low_stock_limit): that number, or null for no warning.
- Writes, only through the database functions (no batch is made here: stock comes in on a supplier's paper, STOCK FROM AN
  INVOICE RULE, 0371; `produce` and its receive_stock call were removed 2026-12-19): `loss` (one of
  record_damage, record_write_off, record_consumption, record_return_to_supplier: the batch staff chose, how many, a
  note), `cancelMovement` (cancel_movement), `correct` (correct_batch: the right quantity, the paper's total, and optionally a new or cleared expiry date),
  `removeBatch` (delete_unused_batch); the Supplier page uses these two on an invoice's line.
- `supabase/inventory.ts`, tested on real rows in `supabase/inventory.int.test.ts` on the development copy of the cloud
  database (NO DUMMY DATA RULE): Riva's owner buys a batch on a paper (bought-product.int.ts: boughtMore), records each
  kind of loss and cancels one, the waiter sells some, and the owner corrects the batch, then writes off what the papers
  still owe; the database answers INSUFFICIENT_STOCK, MOVEMENT_LINKED for a sale, BATCH_TOO_SMALL, BATCH_HAS_MOVEMENTS, and a request key counted once. Its last test records
  a loss on the development shop PC too. `isLow` is in `inventory.test.ts`.
