// shared/services/mock/inventory.test.ts — the pretend stock answers like the database functions do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockInventory } from "./inventory.ts";
import { errorCode } from "../errors.ts";

const db = () => mockInventory({ delayMs: 0 });
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const leftOf = async (d: ReturnType<typeof db>, id: number) => (await d.load()).items.find((i) => i.id === id)!.left;

test("a loss takes units from the batch staff chose, never more than it holds, once per key", async () => {
  const d = db();
  assert.equal(await leftOf(d, 9), 13.5);   // 20 − 6 used − 0.5 damaged
  await d.loss("k1", "damaged", 502, 1.5, "Spilled");
  await d.loss("k1", "damaged", 502, 1.5, "Spilled");
  assert.equal(await leftOf(d, 9), 12);
  assert.equal(await code(d.loss("k2", "write_off", 502, 100, null)), "INSUFFICIENT_STOCK");
  assert.equal(await code(d.loss("k3", "consumed", 502, 0, null)), "NEGATIVE_VALUE");
  assert.equal(await code(d.loss("k4", "returned_to_supplier", 504, 1, null)), "INVALID_VALUE");   // made in-house
});

test("a cancelled loss brings the units back, only once; a sale is cancelled only by its bill", async () => {
  const d = db();
  const m = (await d.product(9)).movements.find((x) => x.type === "damaged")!;
  await d.cancelMovement(m.id, "found it");
  assert.equal(await leftOf(d, 9), 14);
  assert.equal(await code(d.cancelMovement(m.id, "")), "ALREADY_CANCELLED");
  assert.equal(await code(d.cancelMovement(505, "")), "MOVEMENT_LINKED");   // the Cola sale (the first movement)
});

test("a correction never goes below what already left; only an untouched batch is deleted", async () => {
  const d = db();
  assert.equal(await code(d.correct(501, 20, 24000, null)), "BATCH_TOO_SMALL");   // 30 already sold
  await d.correct(501, 50, 25000, "two more on the paper");
  assert.equal(await leftOf(d, 6), 20);
  assert.equal(await code(d.removeBatch(501)), "BATCH_HAS_MOVEMENTS");
  await d.produce("p1", 11, 2, 5000, null);
  const fresh = (await d.product(11)).batches[0];
  await d.removeBatch(fresh.id);
  assert.equal((await d.product(11)).batches.length, 1);
  assert.equal(await code(d.produce("p2", 1, 1, 100, null)), "PRODUCT_IS_PREPARED");
});

test("each product's line: the bar, the soonest expiry, cost each and value come from the batches that still hold some", async () => {
  const cola = (await db().load()).items.find((i) => i.id === 6)!;   // 48 bought for 24,000, 30 sold: 18 left at 500 each
  assert.deepEqual([cola.left, cola.batches, cola.expiry, cola.costEach, cola.value], [18, 1, "2027-03-01", 500, 9000]);
  assert.equal(cola.share, 18 / 48);
  assert.equal((await db().product(6)).batches[0].supplier, "Al-Noor Farms");
});
