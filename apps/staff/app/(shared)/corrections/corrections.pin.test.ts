// apps/staff/app/(shared)/corrections/corrections.pin.test.ts — Corrections: a window saves on the bill it was opened for
// (2026-12-23). Before, Money back and Items back saved on whichever bill the page showed at Save: the list read again
// under an open window (network back) put a newer closed bill first, and "Try again" refunded that one too.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { billShown, canRevalue, tabMoreThanBack } from "./corrections.pin.ts";

test("an open window's bill is the one read and saved on, whatever the page shows by then", () => {
  assert.equal(billShown({ bill: 412 }, 413), 412, "bill 413 became the first row under the window opened for 412");
  assert.equal(billShown({ bill: 412 }, null), 412, "the list is empty or still loading");
});

test("with no bill window open, the page's own bill is read", () => {
  assert.equal(billShown(null, 413), 413);
  assert.equal(billShown({}, 413), 413, "a window without a bill falls back to the page's bill");
  assert.equal(billShown(null, null), null);
});

test("the page stamps every bill window with its bill, and reads and re-reads through it", () => {
  const code = readFileSync(join(import.meta.dirname, "corrections.logic.ts"), "utf8");
  assert.match(code, /setWin\(w\.kind === "overpayment_back" \? w : \{ \.\.\.w, bill: shownId! \}\)/, "open() keeps the bill in the window");
  assert.match(code, /useRecord\(shownId,/, "the bill's dishes and money are read for the window's bill");
  assert.doesNotMatch(code, /number: current\.id/, "the row read again after a save is the window's bill, not the first row");
});

test("canRevalue allows today's rate for foreign payments AND base payments with active foreign change", () => {
  const iqd = { id: 1, code: "IQD", symbol: "IQD", isBase: true };
  const usd = { id: 2, code: "USD", symbol: "$", isBase: false };
  const basePay = { id: 10, currency: iqd };
  const usdPay = { id: 11, currency: usd };
  assert.equal(canRevalue(usdPay, []), true, "foreign payment can always be revalued");
  assert.equal(canRevalue(basePay, []), false, "plain base payment has no rate");
  assert.equal(canRevalue(basePay, [{ isChange: true, isReversal: false, cancelled: false, idPayment: 10, currency: usd }]), true,
    "base payment with active foreign change can be revalued");
  assert.equal(canRevalue(basePay, [{ isChange: true, isReversal: false, cancelled: true, idPayment: 10, currency: usd }]), false,
    "cancelled foreign change does not enable revaluation");
  assert.equal(canRevalue(basePay, [{ isChange: true, isReversal: false, cancelled: false, idPayment: 99, currency: usd }]), false,
    "another payment's foreign change does not enable revaluation");
});

test("tabMoreThanBack rounds decimal tab sums so 0.1 + 0.2 does not exceed 0.3", () => {
  assert.equal(tabMoreThanBack([{ amount: 0.1 }, { amount: 0.2 }], 0.3), false);
  assert.equal(tabMoreThanBack([{ amount: 0.1 }, { amount: 0.201 }], 0.3), true);
  assert.equal(tabMoreThanBack([{ amount: 1.005 }, { amount: 2.005 }], 3.01), false);
  assert.equal(tabMoreThanBack(null, 0.3), false);
});
