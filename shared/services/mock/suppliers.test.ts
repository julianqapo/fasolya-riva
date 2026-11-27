// shared/services/mock/suppliers.test.ts — the pretend suppliers answer like the database functions do.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockSuppliers } from "./suppliers.ts";
import { errorCode } from "../errors.ts";
import { invoiceLeft } from "../suppliers.ts";

const db = () => mockSuppliers({ delayMs: 0 });
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("suppliers: a name is 1 to 200 characters; a request key adds once; a removed one stays removed", async () => {
  const d = db();
  assert.equal(await code(d.addSupplier("k0", "  ", null)), "INVALID_VALUE");
  const a = await d.addSupplier("k1", "Olive House", null);
  assert.equal(await d.addSupplier("k1", "Olive House", null), a);
  const s = (await d.load()).suppliers.find((x) => x.id === a)!;
  await d.updateSupplier(s, { name: "Olive House", email: null, isActive: true, removed: true });
  assert.equal((await d.load()).suppliers.some((x) => x.id === a), false);
  assert.equal(await code(d.updateSupplier(s, { name: "Olive House", email: null, isActive: true, removed: false })), "INVALID_VALUE");
});

test("an invoice grows with each batch received; kitchen-made products and bad amounts are refused", async () => {
  const d = db();
  const inv = await d.addInvoice("i1", 2, 1);
  assert.equal(await code(d.addInvoice("i2", 99, 1)), "NOT_FOUND");
  await d.receive("r1", inv, 10, 10, 15000, null);
  await d.receive("r1", inv, 10, 10, 15000, null);   // the same key: once
  assert.equal(await code(d.receive("r2", inv, 1, 1, 100, null)), "PRODUCT_IS_PREPARED");
  assert.equal(await code(d.receive("r3", inv, 10, 0, 100, null)), "NEGATIVE_VALUE");
  const x = await d.invoice(inv);
  assert.equal(x.invoice.total, 15000);
  assert.equal(x.batches.length, 1);
});

test("payments never go above the invoice, refunds never below 0, a write-off moves no money", async () => {
  const d = db();
  const i = (await d.invoice(1)).invoice;   // 140,000 IQD, 100,000 paid
  assert.equal(invoiceLeft(i), 40000);
  assert.equal(await code(d.pay("p1", 1, "payment", 50000, 1, "cash", null)), "OVERPAY");
  assert.equal(await code(d.pay("p2", 1, "write_off", 1000, 1, "cash", null)), "INVALID_VALUE");
  assert.equal(await code(d.pay("p3", 1, "payment", 1000, 1, null, null)), "INVALID_VALUE");
  assert.equal(await code(d.pay("p4", 1, "refund", 200000, 1, "cash", null)), "REFUND_TOO_BIG");
  await d.pay("p5", 1, "payment", 3000, 2, "cash", null);   // $30.00 = 39,300 IQD
  assert.equal(invoiceLeft((await d.invoice(1)).invoice), 700);
  await d.pay("p6", 1, "write_off", 700, 1, null, "rounding");
  assert.equal((await d.invoice(1)).invoice.isPaid, true);
  assert.equal((await d.load()).suppliers.find((s) => s.id === 1)!.due, 0);
});

test("a cancelled payment counts no more, and only once; a discount never leaves the invoice overpaid", async () => {
  const d = db();
  const pay = (await d.invoice(1)).money[0];
  await d.cancelMoney(pay.id, "typed twice");
  assert.equal(await code(d.cancelMoney(pay.id, "")), "ALREADY_CANCELLED");
  assert.equal((await d.invoice(1)).invoice.paid, 0);
  await d.pay("p1", 1, "payment", 140000, 1, "transfer", null);
  assert.equal(await code(d.setDiscount(1, { type: "percent", value: 10 })), "OVERPAY");
  assert.equal(await code(d.setDiscount(1, { type: "percent", value: 12.5 })), "INVALID_VALUE");
  assert.equal((await d.invoice(1)).discount, null);
});
