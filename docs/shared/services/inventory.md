# Inventory service (`shared/services/inventory.ts`)

What it is for: what the Inventory page needs from the database, as one interface (`InventoryDb`).

- Reads: `list` (the Inventory table) asks list_stock for one page of 50, sorted, filtered, searched and counted by the
  database (TABLE READ RULE); `pageOf` gives the same pages for the pretend service and its tests. `load` (the
  Dashboard's counts only) reads the products kept in stock with item_left and their menu section, and every batch that
  still holds some; from those `summary` works out each product's line (the bar, how many live batches, the soonest expiry, cost each and value
  in the base currency; `isLow` under a quarter: a display rule only). A product's batches (newest first, with their
  invoice's currency and supplier's name) and the movements on them other than sales; the batches' costs only through read_costs('batch', ids) (COST READ RULE;
  a login without the right gets none and the stock still shows).
- Writes, only through the database functions: `produce` (receive_stock, source production, no invoice), `loss` (one of
  record_damage, record_write_off, record_consumption, record_return_to_supplier: the batch staff chose, how many, a
  note), `cancelMovement` (cancel_movement), `correct` (correct_batch: the right quantity and the paper's total),
  `removeBatch` (delete_unused_batch).
- `supabase/inventory.ts` (tested with a fake client; each loss function and its inputs checked against `sql/rpc`),
  `mock/inventory.ts` (INSUFFICIENT_STOCK, a return only from a bought batch, MOVEMENT_LINKED for a sale, BATCH_TOO_SMALL,
  BATCH_HAS_MOVEMENTS, a request key counted once; tested).
