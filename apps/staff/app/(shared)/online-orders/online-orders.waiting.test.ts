// apps/staff/app/(shared)/online-orders/online-orders.waiting.test.ts — Online orders: every order the database lists as
// waiting is on the page (2026-12-23). Before, the page hid an order once the tablet's own clock said its 30 minutes were
// over: a tablet 12 minutes fast hid an order the cloud still held, and nobody could answer it. The hook cannot run in
// node (it imports .tsx), so its rule is read from the source.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const src = readFileSync(join(import.meta.dirname, "online-orders.logic.ts"), "utf8");

test("the waiting list is what the database answered, never cut by this device's clock", () => {
  assert.match(src, /const orders = useMemo\(\(\) => data\?\.orders \?\? \[\], \[data\]\);/);
  assert.doesNotMatch(src, /orders[^\n]*\.filter\([^\n]*expiresAt[^\n]*now/, "no order is taken off the list by expiresAt and the clock");
});

test("an order this device's clock calls over is asked about again, in case its live update was missed", () => {
  assert.match(src, /if \(!anyOver\) return; const h = setInterval\(\(\) => void load\(true\), 60_000\)/);
});
