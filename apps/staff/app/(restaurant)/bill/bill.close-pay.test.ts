// apps/staff/app/(restaurant)/bill/bill.close-pay.test.ts — Close bill saves a payment typed for all that is left, then
// closes, in one tap (owner, 2026-12-07). Why: the window fills in "Exactly 30,000", and Close still answered "save the
// payment first", so the usual "the table pays it all" took two taps. Reads the source: which call carries the payment (inside
// close_bill alone; saved first with its own key beside a debt) is what keeps a refused close or a "Try again" from saving
// it twice; close_bill's 'payment' way itself is tested in sql_test.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const src = readFileSync(join(import.meta.dirname, "bill.logic.ts"), "utf8");
const close = src.slice(src.indexOf("const closeBill = useCallback"), src.indexOf("}, [bill, still, way"));

test("a payment that alone settles the bill goes inside close_bill: one transaction, a refused close saves nothing", () => {
  assert.match(close, /payInClose = !!typedPayment && debtAmount === 0 && writeOffAmount === 0/);
  assert.match(close, /payInClose \? \{ way: "payment", \.\.\.typedPayment \}/);
});

test("with a debt or write-off, the typed payment is saved first, then the bill closes", () => {
  const pay = close.indexOf("db.bills.pay(");
  assert.ok(pay > 0 && pay < close.indexOf("db.bills.close("), "the payment is saved first, then the bill closes");
  assert.match(close, /if \(typedPayment && !payInClose\)/);
});

test("the payment Close saves carries Save payment's own key, so Try again never pays twice", () => {
  assert.match(close, /db\.bills\.pay\(keyFor\("pay"\)/);
  // the save that failed, by name: the payment saved first, or the close. Before (2026-12-17) a close refused while an older payment's
  // key was still kept was taken for that payment's refusal
  assert.match(close, /let step = "close";[\s\S]*step = "pay";\s*await withTimeout\(db\.bills\.pay\([\s\S]*keys\.current\.delete\("pay"\); step = "close";[\s\S]*fail\(e, step\);/,
    "a failed payment keeps its key for Try again");
});

test("only a payment that covers part of what is left is still refused with SAVE_PAYMENT_FIRST", () => {
  assert.match(close, /handedBase < still\) return setProblem\("SAVE_PAYMENT_FIRST"\)/);
  assert.doesNotMatch(close, /payAuto\)\) return setProblem\("SAVE_PAYMENT_FIRST"\)/, "the old refusal of every typed payment");
});
