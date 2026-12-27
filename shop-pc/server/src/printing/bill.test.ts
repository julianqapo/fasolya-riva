// shop-pc/server/src/printing/bill.test.ts — the bills printer's paper (bill.ts, BILL PRINT RULE): amounts in their
// currency's own units, a bill and a receipt differ, every dish and every payment adds to the paper's length, it fits
// 58 mm paper, and a type's words are its own.
import { test } from "node:test";
import assert from "node:assert/strict";
import { amount, drawBill, label, type BillPrint } from "./bill.ts";
import { billWords } from "../business-types/index.ts";

const IQD = { code: "IQD", symbol: "IQD" }, USD = { code: "USD", symbol: "$" };
const base: BillPrint = { id_reservation: 412, kind: "bill", since: "2026-12-06T19:00:00Z", place: "5", order_type: "on_site", business: "Riva",
  opened_at: "2026-12-06T18:00:00Z", closed_at: null, currency: IQD, total: 45000, final_total: 40000, paid: 0,
  lines: [{ product: { ar: "برغر", en: "Burger" }, quantity: 2, price: 15000, amount: 30000 }, { product: { en: "Juice" }, quantity: 1.5, price: 10000, amount: 15000 }],
  money: [] };
const same = (a: { dots: Uint8Array }, b: { dots: Uint8Array }) => a.dots.length === b.dots.length && a.dots.every((d, i) => d === b.dots[i]);

test("amounts read as people write them, in their currency's units", () => {
  assert.equal(amount(45000, IQD), "45,000 IQD");
  assert.equal(amount(20.5, USD), "20.50 USD");
  assert.equal(amount("45000.000", IQD), "45,000 IQD", "numeric comes from the database as text");
  assert.equal(amount("6666.667", IQD), "6,666.667 IQD");
  assert.equal(amount(-1500, IQD), "-1,500 IQD");
  assert.equal(amount("30000", null), "30,000", "a dish's line: no currency, the total says it");
});

test("a bill and its receipt are different papers; each dish and each payment adds to its length; it fits 58 mm paper", () => {
  const bill = drawBill(base);
  assert.equal(bill.width, 576, "80 mm paper");
  assert.ok(bill.dots.some((d) => d === 1), "something printed");
  const receipt = drawBill({ ...base, kind: "receipt", closed_at: "2026-12-06T19:30:00Z", paid: 40000,
    money: [{ type: "payment", method: "cash", change: false, amount: 20000, currency: IQD, customer: null },
            { type: "payment", method: "cash", change: false, amount: 20, currency: USD, customer: null },
            { type: "refund", method: "cash", change: true, amount: -6200, currency: IQD, customer: null },
            { type: "debt", method: null, change: false, amount: 1000, currency: IQD, customer: "Karim" }] });
  assert.ok(!same(bill, receipt), "a receipt is not the bill");
  assert.ok(receipt.height > bill.height, "its payments make it longer");
  const more = drawBill({ ...base, lines: [...base.lines, ...base.lines, ...base.lines] });
  assert.ok(more.height > bill.height, "every dish is on it");
  const small = drawBill(base, { width: 384 });
  assert.equal(small.width, 384, "58 mm paper");
  assert.ok(small.height >= bill.height, "narrower paper wraps, never cuts");
});

test("a type's words are its own; none given: the restaurant's", () => {
  assert.ok(same(drawBill(base), drawBill(base, { words: billWords("restaurant") })));
  assert.ok(!same(drawBill(base), drawBill(base, { words: { ...billWords("restaurant"), place: "غرفة" } })), "a hotel's Room 5 is not Table 5");
});

test("overpayments and overpayment returns use their own labels, never Tip", () => {
  const W = billWords("restaurant");
  assert.deepEqual(label({ type: "overpayment", method: "card", change: false, amount: 20000, currency: IQD, customer: null }, W),
    { text: W.overpayment, plain: false });
  assert.deepEqual(label({ type: "overpayment", method: "cash", change: false, amount: -20000, currency: IQD, customer: null }, W),
    { text: W.overpayment_back, plain: true });
  assert.deepEqual(label({ type: "tip", method: "cash", change: false, amount: 20000, currency: IQD, customer: null }, W),
    { text: W.tip, plain: false });
  const tipReceipt = drawBill({ ...base, kind: "receipt", closed_at: "2026-12-06T19:30:00Z", paid: 40000,
    money: [{ type: "tip", method: "card", change: false, amount: 20000, currency: IQD, customer: null }] });
  const opReceipt = drawBill({ ...base, kind: "receipt", closed_at: "2026-12-06T19:30:00Z", paid: 40000,
    money: [{ type: "overpayment", method: "card", change: false, amount: 20000, currency: IQD, customer: null }] });
  const opBackReceipt = drawBill({ ...base, kind: "receipt", closed_at: "2026-12-06T19:30:00Z", paid: 40000,
    money: [{ type: "overpayment", method: "cash", change: false, amount: -20000, currency: IQD, customer: null }] });
  assert.ok(!same(tipReceipt, opReceipt), "overpayment does not render as Tip");
  assert.ok(!same(opReceipt, opBackReceipt), "overpayment return renders distinctly from overpayment received");
});
