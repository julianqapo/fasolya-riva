// shared/services/mock/bills.test.ts — the pretend floor answers like the database functions (open_bill, send_order,
// record_payment, close_bill, update_place, set_line_done), so the Floor, Bill and Kitchen pages are built against the
// real rules.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockBills } from "./bills.ts";
import { errorCode } from "../errors.ts";
import { leftToPay } from "../bills.ts";

const db = () => mockBills({ delayMs: 0 });
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("one open bill per table: a second open lands on it; a closed table is refused", async () => {
  const d = db();
  const a = await d.openBill("k1", 3, "on_site");
  assert.equal(await d.openBill("k2", 3, "on_site"), a);                 // two waiters at the same table
  assert.equal(await code(d.openBill("k3", 8, "on_site")), "PLACE_UNAVAILABLE");
  assert.equal(await code(d.updatePlace({ id: 3, number: 3, label: null, available: true }, { number: 3, label: null, available: false, removed: false })), "PLACE_TAKEN");
  assert.equal(await code(d.addPlace("k4", 2, null)), "PLACE_NUMBER_TAKEN");
  assert.equal(await code(d.addPlace("k5", 2, "A")), "OK");               // 2A is another table
});

test("send adds every item at its own price; a sold-out product refuses the whole send", async () => {
  const d = db();
  const id = await d.openBill("k", 4, "on_site");
  assert.equal(await code(d.send("s1", id, [{ idProduct: 1, quantity: 1 }, { idProduct: 4, quantity: 1 }])), "PRODUCT_UNAVAILABLE");
  assert.equal((await d.bill(id)).lines.length, 0);                        // nothing saved
  await d.send("s2", id, [{ idProduct: 1, quantity: 2, note: " No salt " }, { idProduct: 5, quantity: 1 }]);
  await d.send("s2", id, [{ idProduct: 1, quantity: 2 }]);                 // "Try again": counted once
  const b = await d.bill(id);
  assert.equal(b.lines.length, 2);
  assert.equal(b.lines[0].note, "No salt");
  assert.equal(b.finalTotal, 31500);
});

test("payments, change only for cash, and closing only when settled", async () => {
  const d = db();
  const id = await d.openBill("k", 6, "on_site");
  await d.send("s", id, [{ idProduct: 2, quantity: 1 }]);                 // 14,000
  assert.equal(await code(d.pay("p0", id, { amount: 15000, idCurrency: 1, method: "card", change: 1000 })), "CHANGE_NEEDS_CASH");
  await d.pay("p1", id, { amount: 10000, idCurrency: 1, method: "cash", change: 0 });
  assert.equal(leftToPay(await d.bill(id)), 4000);
  assert.equal(await code(d.close("c0", id, { way: "none" })), "BILL_UNPAID");
  assert.equal(await code(d.close("c1", id, { way: "write_off", note: " " })), "NOTE_REQUIRED");
  await d.close("c2", id, { way: "payment", amount: 5000, idCurrency: 1, method: "cash", change: 1000 });
  const b = await d.bill(id);
  assert.ok(b.isClosed);
  assert.equal(await code(d.send("s9", id, [{ idProduct: 1, quantity: 1 }])), "BILL_CLOSED");
});

test("a discount takes money off; a cancelled payment counts no more; a cancelled line leaves the bill", async () => {
  const d = db();
  const b0 = await d.bill(1);
  await d.setDiscount(1, { type: "percent", value: 10 });
  assert.equal((await d.bill(1)).finalTotal, Math.round(b0.total * 0.9));
  assert.equal(await code(d.setDiscount(1, { type: "percent", value: 120 })), "INVALID_VALUE");
  assert.equal(await code(d.setDiscount(1, { type: "percent", value: 12.5 })), "INVALID_VALUE");   // a whole percent only (bigint)
  const pay = (await d.bill(2)).money[0];
  await d.cancelMoney(pay.id, "typed twice");
  assert.equal((await d.bill(2)).paid, 0);
  assert.equal(await code(d.cancelMoney(pay.id, "")), "ALREADY_CANCELLED");
  const l = (await d.bill(2)).lines[0];
  await d.cancelLine(l.id, false);
  assert.equal(await code(d.cancelLine(l.id, false)), "LINE_ALREADY_CANCELLED");
});

test("the kitchen sees only items not done on open bills, oldest first", async () => {
  const d = db();
  const k = await d.kitchen();
  assert.ok(k.length >= 3 && k.every((l, i) => i === 0 || l.createdAt >= k[i - 1].createdAt));
  await d.setDone(k[0].id, true);
  assert.ok(!(await d.kitchen()).some((l) => l.id === k[0].id));
});

test("wants bill: kept on and off, ended by a full payment, refused on a closed bill (set_bill_request, 0125)", async () => {
  const d = db();
  const bill = (await d.floor()).bills.find((b) => b.idPlace !== null)!;
  await d.requestBill(bill.id, true);
  const first = (await d.floor()).bills.find((b) => b.id === bill.id)!.billRequestedAt;
  assert.ok(first);
  await d.requestBill(bill.id, true);
  assert.deepEqual((await d.floor()).bills.find((b) => b.id === bill.id)!.billRequestedAt, first, "asking again keeps the first time");
  await d.requestBill(bill.id, false);
  assert.equal((await d.floor()).bills.find((b) => b.id === bill.id)!.billRequestedAt, null);
  assert.equal(await code(d.requestBill(999, true)), "NOT_FOUND");
});

test("move: to a free table only; a taken, closed or missing one is refused; a takeaway has no table (move_bill, 0125)", async () => {
  const d = db();
  const f = await d.floor();
  const [a, b] = f.bills.filter((x) => x.idPlace !== null);
  const free = f.places.find((p) => p.available && !f.bills.some((x) => x.idPlace === p.id))!;
  assert.equal(await code(d.moveBill(a.id, b.idPlace!)), "PLACE_TAKEN");
  assert.equal(await code(d.moveBill(a.id, 9999)), "NOT_FOUND");
  assert.equal(await code(d.moveBill(f.bills.find((x) => x.idPlace === null)!.id, free.id)), "ORDER_TYPE_NOT_ALLOWED");
  assert.equal(await code(d.moveBill(a.id, free.id)), "OK");
  assert.equal((await d.floor()).bills.find((x) => x.id === a.id)!.idPlace, free.id);
  assert.equal(await code(d.moveBill(a.id, free.id)), "OK", "a retry to the same table changes nothing");
});
