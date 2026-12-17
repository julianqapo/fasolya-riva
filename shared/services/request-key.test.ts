// shared/services/request-key.test.ts — request keys (request-key.ts): a valid version-4 UUID, never the same twice; and the
// guard that no app or service code calls crypto.randomUUID, which a plain http page (the emergency page) does not have.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { BEFORE_THE_KEY, RequestKeys, newRequestKey } from "./request-key.ts";
import { DbError, beforeTheSave } from "./errors.ts";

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

// FREEZE RULE (owner, 2026-12-16, narrowed 2026-12-17): only a save whose answer is not known locks, and only itself
const refusal = (code: string) => { const e = new DbError(code); e.refused = true; return e; };   // as toDbError marks fn_raise's

test("a save the database refused locks nothing, and its next try is a new one", () => {
  const keys = new RequestKeys();
  const first = keys.key("invoice");
  keys.failed("invoice", refusal("QUANTITY_WHOLE"));
  assert.equal(keys.frozen("invoice"), false, "the one wrong quantity can be corrected, the other 13 lines stay");
  assert.notEqual(keys.key("invoice"), first, "nothing was saved: the corrected invoice is a new action");
});

test("a save whose answer is not known locks its own fields only, and sends the same key again", () => {
  for (const e of [new DbError("TIMEOUT"), new DbError("OFFLINE"), new DbError("DATABASE_BUSY"), new DbError("CLOUD_UNREACHABLE"), new Error("a bug")]) {
    const keys = new RequestKeys();
    const send = keys.key("send");
    keys.key("pay");
    const quiet = console.error; console.error = () => {};   // an unforeseen failure is written for the developer
    try { keys.failed("send", e); } finally { console.error = quiet; }
    assert.equal(keys.frozen("send"), true, String(e));
    assert.equal(keys.frozen("pay"), false, "two coffees not sent never lock the payment of the dinner");
    assert.equal(keys.key("send"), send, "Try again saves nothing twice");
  }
});

test("Try again refused after a lost answer: the first try was not saved either, unless the refusal came before the key", () => {
  const keys = new RequestKeys();
  const first = keys.key("pay");
  keys.failed("pay", new DbError("TIMEOUT"));
  keys.key("pay"); keys.failed("pay", refusal("NO_PERMISSION"));
  assert.equal(keys.frozen("pay"), true, "the login was refused, which says nothing about the first try");
  assert.equal(keys.key("pay"), first);
  keys.failed("pay", refusal("NOTHING_DUE"));
  assert.equal(keys.frozen("pay"), false, "a saved first try would have been answered, not refused");
  const deposit = new RequestKeys();
  deposit.key("deposit"); deposit.failed("deposit", new DbError("TIMEOUT"));
  deposit.failed("deposit", beforeTheSave(refusal("NOT_FOUND")));
  assert.equal(deposit.frozen("deposit"), true, "a step before the save refused: nothing is known about the save");
});

test("the page hears every change: a Try again that worked, a cancel, and nothing from a window already closed", () => {
  let frozen: readonly string[] = [];
  const keys = new RequestKeys((f) => { frozen = f; });
  keys.key("expense"); keys.failed("expense", new DbError("TIMEOUT"));
  assert.deepEqual(frozen, ["expense"]);
  keys.delete("expense");   // Try again worked
  assert.deepEqual(frozen, [], "before 2026-12-17 the next window opened was still locked");
  keys.key("cash"); keys.failed("cash", new DbError("OFFLINE")); keys.cancel();
  assert.deepEqual(frozen, []);
  const slow = keys.key("cash");
  keys.leave();   // closed while it was saving
  keys.failed("cash", new DbError("TIMEOUT"));
  assert.deepEqual(frozen, [], "the next window is not locked by the one before");
  assert.equal(keys.left("cash"), true, "its key is kept as one left behind (SAVED_WITH_EARLIER)");
  assert.equal(keys.key("cash"), slow);
  keys.failed("cash", new DbError("TIMEOUT"));
  assert.deepEqual(frozen, ["cash"], "sent again from a window that is open: it locks");
});

test("GUARD: every code the login check raises before the key is looked at is listed", () => {
  const raised = ["fn_staff_login", "fn_block_on_lockdown"].flatMap((f) => [...readFileSync(`sql/rpc/${f}.sql`, "utf8").matchAll(/fn_raise\('([A-Z_]+)'/g)].map((m) => m[1]));
  assert.ok(raised.length >= 8, "the guard sees the login check's codes");
  // NOT_FOUND there is a login of a business that does not exist, which no login is
  assert.deepEqual([...new Set(raised)].filter((c) => c !== "NOT_FOUND" && !BEFORE_THE_KEY.includes(c)), []);
});

test("GUARD: a staff function that takes a request key raises nothing of its own before it looks at the key", () => {
  const early = globSync("sql/rpc/*.sql").filter((f) => {
    const s = readFileSync(f, "utf8"), body = s.slice(s.indexOf("CREATE FUNCTION"));
    const at = body.indexOf("fn_request_key_begin(l.o_id_business");
    return at > 0 && /public\.fn_staff_login\(/.test(body.slice(0, at)) && /fn_raise\(/.test(body.slice(0, at));
  }).map((f) => f.replace(/^.*[\\/]/, ""));
  // remove_discount: no bill and no invoice given; give_back_online_payment: a hybrid bill on the cloud, or no choice made. A page
  // sends neither, and their windows' saves are answered the same on every try
  assert.deepEqual(early.sort(), ["give_back_online_payment.sql", "remove_discount.sql"]);
});
