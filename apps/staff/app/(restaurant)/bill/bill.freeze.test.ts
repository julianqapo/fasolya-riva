// apps/staff/app/(restaurant)/bill/bill.freeze.test.ts — on the Bill a failed save freezes only what it sent (FREEZE RULE,
// owner 2026-12-16; split 2026-12-18): a failed Send freezes the dishes under "Not sent yet", never a window, and a window's
// failed save freezes that window only. Why: a failed Send froze every window. Example: Send failed on table 5 (40,000
// left); Take payment opened locked on Cash and 40,000, so the guest's 25,000 card payment could not be taken, and Save
// payment would have saved reservation_transaction.payment_method 'cash', amount 40,000. On a phone Clear was locked too.
// Reads the source, as bill.pay-again.test.ts does; RequestKeys.frozen(which) itself is tested in shared/services.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (f: string) => readFileSync(join(import.meta.dirname, f), "utf8");
const logic = read("bill.logic.ts"), windows = read("bill.windows.tsx"), sections = read("bill.sections.tsx");

test("the windows' freeze leaves out the Send, and the dishes' freeze is the Send's only", () => {
  assert.match(logic, /setFrozen\(keys\.current\.frozen\(\(w\) => w !== "send"\)\)/, "windows: every key but the Send");
  assert.match(logic, /setCartFrozen\(keys\.current\.frozen\(\(w\) => w === "send"\)\)/, "dishes: the Send alone");
  assert.doesNotMatch(logic, /keys\.current\.frozen\(\)/, "never the page-wide freeze: it locks Pay after a failed Send");
  for (const [name, at] of [["addToCart", "const addToCart"], ["setCartNote", "const setCartNote"]] as const) {
    const fn = logic.slice(logic.indexOf(at), logic.indexOf("\n  }", logic.indexOf(at)));
    assert.match(fn, /keys\.current\.frozen\(\(w\) => w === "send"\)/, `${name} is stopped only by a failed Send`);
  }
});

test("leaving a window (Close or Back) cancels its frozen try, never the dishes'", () => {
  for (const at of ["const close = useCallback(", "const done = useCallback("]) {
    const fn = logic.slice(logic.indexOf(at), logic.indexOf("\n", logic.indexOf(at)));
    assert.match(fn, /keys\.current\.cancel\(\(w\) => w !== "send"\); refreeze\(\)/, `${at} cancels the window's frozen key`);
  }
});

test("only the dish window follows a failed Send; every other window only its own save", () => {
  const modals = [...windows.matchAll(/<Modal frozen=\{s\.(\w+)\}[^>]*?open=\{([^}]*)\}/g)].map((m) => [m[2], m[1]]);
  assert.ok(modals.length >= 10, "the guard sees the Bill's windows");
  for (const [open, frozen] of modals)
    assert.equal(frozen, open === "id !== null" ? "cartFrozen" : "frozen", `the window open={${open}}`);
});

test("Clear shows for a failed Send only, and the dish buttons fade while the dishes are frozen", () => {
  assert.match(sections, /\{s\.cartFrozen && waiting > 0 && <Button[^>]*onClick=\{\(\) => s\.clearCart\(\)\}/);
  assert.equal([...sections.matchAll(/disabled=\{s\.cartFrozen\} onClick=\{\(\) => s\.addToCart\(/g)].length
    + [...sections.matchAll(/disabled=\{s\.cartFrozen\}\s+onClick=\{\(\) => s\.addToCart\(/g)].length >= 3, true, "−, + and the menu's +");
  assert.match(windows, /data-help="photo-add" disabled=\{s\.cartFrozen\}/);
  assert.match(windows, /data-help="cart-remove" disabled=\{s\.cartFrozen\}/);
});
