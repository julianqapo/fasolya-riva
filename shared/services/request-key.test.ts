// shared/services/request-key.test.ts — request keys (request-key.ts): a valid version-4 UUID, never the same twice; and the
// guard that no app or service code calls crypto.randomUUID, which a plain http page (the emergency page) does not have.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { RequestKeys, newRequestKey } from "./request-key.ts";

test("a version-4 UUID, a new one each time", () => {
  const a = newRequestKey(), b = newRequestKey();
  assert.match(a, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  assert.notEqual(a, b);
});

test("GUARD: no app or service code uses crypto.randomUUID (missing on the plain emergency page)", () => {
  const files = [...globSync("apps/*/app/**/*.{ts,tsx}"), ...globSync("shared/**/*.{ts,tsx}")].filter((f) => !f.endsWith(".test.ts") && !f.includes("node_modules"));
  const users = files.filter((f) => /crypto\.randomUUID\(/.test(readFileSync(f, "utf8")));
  assert.deepEqual(users, []);
});

// RequestKeys (owner, 2026-12-15): a key lives until its action is saved, also through a closed window, and says when it did
test("an action keeps its key until saved, also through a closed window, and says it was left", () => {
  const keys = new RequestKeys();
  const first = keys.key("expense");
  assert.equal(keys.key("expense"), first, "Try again in the same window: the same key");
  assert.equal(keys.left("expense"), false, "the same window: not left");
  assert.notEqual(keys.key("cash"), first, "another action: its own key");
  keys.leave();   // the window closed with the reply lost
  assert.equal(keys.key("expense"), first, "the window opened again: still the same key, so a retry saves nothing twice");
  assert.equal(keys.left("expense"), true, "kept through a closed window: the page says the save counted as the first");
  keys.delete("expense");   // saved
  assert.notEqual(keys.key("expense"), first, "the next tap is a new action");
  assert.equal(keys.left("expense"), false);
  const bill = new RequestKeys();
  bill.key("send"); bill.key("pay");
  bill.leave((w) => w === "send");   // the Bill's dishes cleared
  assert.equal(bill.left("send"), true);
  assert.equal(bill.left("pay"), false, "leave(which) marks only those it picks");
});

// FREEZE RULE per thing (2026-12-18): the Bill asks its dishes (send) apart from its windows, so a failed Send never locks Pay.
// Example: Send failed on table 5; Take payment opened locked on Cash and 40,000, and a 25,000 card payment could not be taken.
test("frozen(which) answers only for the actions it picks, and cancel(which) forgets only those", () => {
  const bill = new RequestKeys();
  bill.key("send"); bill.key("pay");
  bill.freeze("send");   // the Send failed
  assert.equal(bill.frozen((w) => w === "send"), true, "the dishes are frozen");
  assert.equal(bill.frozen((w) => w !== "send"), false, "the windows are not: Take payment opens as usual");
  assert.equal(bill.frozen(), true, "asked about all, it still says one is frozen");
  bill.freeze("pay");    // then a payment failed in its own window
  bill.cancel((w) => w !== "send");   // its window closed: cancelled
  assert.equal(bill.has("pay"), false, "the payment's frozen key is forgotten: the next Save is a new action");
  assert.equal(bill.frozen((w) => w === "send"), true, "closing a window never unfreezes the dishes");
  bill.cancel((w) => w === "send");   // Clear
  assert.equal(bill.frozen(), false);
});

// FREEZE RULE only when no answer came (owner, 2026-12-18): a refusal saved nothing, so its fields stay open with a new key
test("failed freezes only when no answer came; a refusal forgets the key and freezes nothing", () => {
  const keys = new RequestKeys();
  const first = keys.key("out");
  keys.failed("out", "TIMEOUT");
  assert.equal(keys.frozen(), true, "no answer: it may have been saved, so the fields freeze");
  assert.equal(keys.key("out"), first, "and Try again sends the same key");
  keys.cancel();
  const second = keys.key("out");
  keys.failed("out", "INSUFFICIENT_STOCK");
  assert.equal(keys.frozen(), false, "a refusal: the fields stay open");
  assert.notEqual(keys.key("out"), second, "and the next tap is a new action");
  for (const c of ["OFFLINE", "UNKNOWN", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"]) {
    keys.key("out"); keys.failed("out", c); assert.equal(keys.frozen(), true, `${c} freezes`); keys.cancel();
  }
});
