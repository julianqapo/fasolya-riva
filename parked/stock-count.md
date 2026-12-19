# Parked design: stock count

**Status: parked by the owner (2026-11-17). Not part of the app. Do not build or use it.**
Bring it up only if a real need appears, e.g. system stock no longer matches the shelf
(theft, unrecorded breakage, short deliveries, off consumption estimates) and there is no
way to correct it. Then remind the owner this design exists and ask before using it.

## The problem it solves

The system only knows what people record. Over weeks it drifts from the shelf: the system
says 18 cans of cola, the fridge holds 15. Today stock can only be taken out with a reason
(damaged, write-off) and never added back, so there is no honest way to bring the system back
to the real stock.

## The design

### Permission

`access_list` gets a seeded entry "Stock count". Only staff with an active
`access_permission` for it, or the owner (`is_admin`), may record a count.
Why: a count can hide stock that went missing, so the owner decides who may do it.

### New table

```
stock_count (immutable ledger: rows are never edited or deleted):
-id
-id_business
-id_product          (the finished product that was counted)
-expected_quantity   (NUMERIC(14,3). The sellable stock the screen showed when counting started.)
-counted_quantity    (NUMERIC(14,3), >= 0. What staff actually counted on the shelf.)
-difference          (NUMERIC(14,3). counted − expected. Negative = missing, positive = more
                      than the system knew, 0 = it matched.)
-id_staff            (who counted)
-note
-created_at

PRIMARY KEY (id_business, id)
CHECK (counted_quantity >= 0)
CHECK (difference = counted_quantity - expected_quantity)
UPDATE and DELETE blocked by trg_stock_count_immutable → fn_raise_immutable.
A wrong count is corrected by counting again, never by editing a count.
```

### Function

`record_stock_count(p_id_product, p_expected, p_counted, p_note, p_expiry_date)`, one transaction:
1. Check the "Stock count" permission; otherwise raise.
2. Only finished products (`is_prepared = false`); prepared products have no stock.
3. Insert the `stock_count` row; difference = p_counted − p_expected.
4. difference < 0: take |difference| from non-expired batches in FEFO/FIFO order (same as
   `fn_place_order_line`), one `product_finish_movement` per batch, type `'stock_count'`,
   `id_stock_count` = this count. Not enough in the batches → raise INSUFFICIENT_STOCK
   (the count is wrong; count again).
5. difference > 0: insert one `product_finish` batch, source `'stock_count'`,
   quantity = difference, `id_stock_count` = this count, cost = `cost_base` of the product's
   latest batch (0 if none), `expiry_date` = p_expiry_date (optional).
6. difference = 0: only the count row (proof the product was checked).

Why counted − expected (what the screen showed when counting started): sales during the count
lower the system and the shelf alike. Screen 18, counted 15, 2 sold meanwhile (system 16):
correction −3 → 13, which is what is on the shelf.

Expired batches are not part of a count (it compares with sellable stock); write them off
first. A count never touches the cash drawer, supplier invoices or prepared products.
Reports show stock missing by counts as its own line (−quantity × batch cost_base).

### Changes needed elsewhere in `sql/` when it is used

- Required functions list (WRITE-FLOW RULE): add `record_stock_count`.
- `product_finish`: add `id_stock_count` (nullable); a new batch has its invoice or its count, never both
  (`product_finish.source` was removed in 0372: a batch is bought when it has its invoice; the batch guard
  trg_product_finish_not_prepared then lets a counted batch in). `cost` / `cost_base`: base currency for a counted batch.
- `product_finish_movement.type`: add `'stock_count'` ("a count found less on the shelf than
  the system had; the reason is unknown"); add `id_stock_count` (FK → stock_count); add
  `record_stock_count` to "Who writes it".
- Add `stock_count` to group 1, BOTH, SYNCED of WHERE EACH TABLE EXISTS, to the sync
  worker's append-only list (CONFLICT HANDLING), and to the immutability guards
  (the "Eight append-only tables" list, which becomes nine, plus `trg_stock_count_immutable`).
- Add `stock_count` to the "never hard-deleted" list of the SOFT-DELETE RULE.
- Add its migration in `sql/migrations/` (CLAUDE.md section 4).
