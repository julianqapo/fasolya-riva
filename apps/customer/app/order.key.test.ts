// apps/customer/app/order.key.test.ts — the order's request key is kept on the device with its basket (order.key.ts;
// review, 2026-12-23). Before, a reload kept the basket and made a new key, so an order whose answer was lost was sent a
// second time. Plain rules on a key and a store; the hook cannot run in node (it imports .tsx), so its use of them is
// read from the source. That one key saves one order is tested in the database (sql_test, REQUEST KEY RULE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { orderKey, nextOrderKey } from "./order.key.ts";

const device = () => { const m = new Map<string, string>(); const d = { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v) }; return () => d; };
const counter = () => { let n = 0; return () => `key-${++n}`; };

test("a reload sends the same key; another place has its own; a sent order gets a new one", () => {
  const store = device(), fresh = counter();
  const first = orderKey(store, "riva", fresh);
  assert.equal(orderKey(store, "riva", fresh), first, "the page loaded again: the same key as before");
  assert.notEqual(orderKey(store, "adam-grill", fresh), first, "another place, another order");
  const next = nextOrderKey(store, "riva", fresh);
  assert.notEqual(next, first);
  assert.equal(orderKey(store, "riva", fresh), next, "and the new one is kept the same way");
});

test("a device that keeps nothing still gets a key", () => {
  const broken = () => { throw new Error("storage blocked"); };
  assert.equal(orderKey(broken, "riva", counter()), "key-1");
  assert.equal(nextOrderKey(broken, "riva", counter()), "key-1");
});

test("the ordering logic takes its key from the device and renews it only with the basket", () => {
  const src = readFileSync(join(import.meta.dirname, "order.logic.ts"), "utf8");
  assert.match(src, /key\.current = orderKey\(\(\) => sessionStorage, slug, newRequestKey\)/, "read with the basket");
  assert.match(src, /const renewKey = \(\) => \{ key\.current = nextOrderKey\(\(\) => sessionStorage, slug, newRequestKey\); \};/, "a new key is kept too");
  assert.equal(src.match(/save\(\{\}, \{\}\); renewKey\(\);/g)?.length, 2, "sent, and already sent: basket emptied and key renewed together");
  assert.equal(src.match(/renewKey\(\)/g)?.length, 2, "and never renewed anywhere else");
});
