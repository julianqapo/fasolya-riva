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
  assert.match(close, /fail\(e, keys\.current\.has\("pay"\) \? "pay" : "close"\)/, "a failed payment keeps its key for Try again");
});

test("only a payment that covers part of what is left is still refused with SAVE_PAYMENT_FIRST", () => {
  assert.match(close, /handedBase < still\) return setProblem\("SAVE_PAYMENT_FIRST"\)/);
  assert.doesNotMatch(close, /payAuto\)\) return setProblem\("SAVE_PAYMENT_FIRST"\)/, "the old refusal of every typed payment");
});

// 2026-12-23: Save payment in the Close window read the bill back inside the try that saved the payment, after its key was
// forgotten. Example: reservation_transaction.amount 20,000 is saved, the read back times out, the window says "no answer"
// with 20,000 still typed and nothing frozen; the next tap saves it again with a new key: reservation.paid 40,000 for 20,000
// handed over. Close bill had its own catch; the read back now never fails, for every caller.
test("after a saved payment, a bill that cannot be read back empties the typed amount: it is never sent again with a new key", () => {
  const from = src.indexOf("const payFormAgain = async");
  const again = src.slice(from, src.indexOf("const savePayment = useCallback", from));
  const read = again.indexOf("await withTimeout(db.bills.bill(id))"), caught = again.indexOf("} catch {");
  assert.ok(again.indexOf("try {") > 0 && again.indexOf("try {") < read && read < caught, "the read back is inside its own try");
  assert.match(again.slice(caught), /setPayAuto\(false\); setPay\(\(f\) => \(\{ \.\.\.f, amount: "" \}\)\)/, "no answer: the amount is emptied");
  assert.doesNotMatch(again.slice(caught), /throw/, "it never fails");
  // the change choice goes with the amount, as it does after a bill read back (2026-12-23): "5,000 back" stayed chosen, and
  // the next payment of 40,000 for 30,000 saved 5,000 change and a 5,000 tip without asking the cashier (EXTRA_REQUIRED)
  for (const part of [again.slice(read, caught), again.slice(caught)])
    assert.match(part, /setExtraWay\(null\); setBack\(""\);/, "the change choice is cleared, read back or not");
  // every caller comes after the payment was saved and its key forgotten
  const calls = [...src.matchAll(/await payFormAgain\(bill\.id\)/g)];
  assert.equal(calls.length, 2, "Save payment in the Close window, and the payment Close bill saves first");
  for (const c of calls) assert.match(src.slice(c.index - 700, c.index), /keys\.current\.delete\("pay"\)/);
});
