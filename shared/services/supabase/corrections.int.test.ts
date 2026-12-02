// shared/services/supabase/corrections.int.test.ts — the Corrections service on real rows (NO DUMMY DATA RULE): on the
// development shop PC database Riva's waiter sells two dishes on a takeaway paid by card, and the owner later corrects the
// closed bill as a real complaint goes: money back, one dish returned, and the payment saved with the wrong method and
// amount; after each one the database keeps the bill balanced (CLOSED BILL BALANCE RULE). Money goes back by card, so the
// drawer is never touched. Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseCorrections } from "./corrections.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseMenu } from "./menu.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { leftToPay, type BillsDb } from "../bills.ts";
import type { CorrectionsDb, ClosedQuery } from "../corrections.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
let dev: DevServer, owner: CorrectionsDb, waiter: CorrectionsDb, adam: CorrectionsDb, bills: BillsDb, ownerBills: BillsDb;
let base = 0, dish = 0, price = 0, bill = 0;
const opened: number[] = [];
const q = (more: Partial<ClosedQuery> = {}): ClosedQuery => ({ period: "today", number: bill, sort: "closed", descending: true, offset: 0, ...more });
/** The bill as the Corrections page reads it, and its money and items as the Bill page reads them. */
const closed = async () => (await owner.page(q())).rows[0];
const balanced = async () => { const b = await ownerBills.bill(bill); assert.equal(b.paid, b.finalTotal, "the closed bill stays balanced"); return b; };

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const o = await dev.owner(1), w = await dev.waiter("riva");
  owner = supabaseCorrections(o, () => {});
  waiter = supabaseCorrections(w, () => {});
  adam = supabaseCorrections(await dev.owner(2), () => {});
  bills = supabaseBills(w, () => {});
  ownerBills = supabaseBills(o, () => {});
  base = (await ownerBills.floor()).base.id;
  const d = (await supabaseMenu(o, () => {}).load()).products.find((p) => p.isPrepared && p.isActive && p.price !== null && p.price > 2000)!;
  dish = d.id; price = d.price!;
});
after(async () => {
  if (skip) return;
  try {
    for (const id of opened) {
      const b = await ownerBills.bill(id);
      if (!b.isClosed) await ownerBills.close(newRequestKey(), id, leftToPay(b) > 0 ? { way: "write_off", note: "test day ends" } : { way: "none" });
    }
  } finally { await dev.close(); }
});

test("a closed bill is found by its number in today's list; only a login with corrections reads it; Adam never sees it", { skip }, async () => {
  bill = await bills.openBill(newRequestKey(), null, "takeaway");
  opened.push(bill);
  await bills.send(newRequestKey(), bill, [{ idProduct: dish, quantity: 2 }]);
  await bills.close(newRequestKey(), bill, { way: "payment", amount: 2 * price, idCurrency: base, method: "card", change: 0 });
  const b = await closed();
  assert.deepEqual([b.id, b.orderType, b.placeNumber, b.finalTotal], [bill, "takeaway", null, 2 * price]);
  assert.equal((await owner.page(q())).total, 1);
  const today = await owner.page(q({ number: null, sort: "bill" }));
  assert.ok(today.rows.every((r, i, a) => i === 0 || a[i - 1].id > r.id), "the last bill first");
  assert.equal(today.rows.length, Math.min(50, today.total));
  assert.equal(await code(waiter.page(q())), "NO_PERMISSION");
  assert.equal((await adam.page(q())).total, 0);
});

test("money back for a complaint: a why needed, never more than the bill, once per key, never on an open bill", { skip }, async () => {
  assert.equal(await code(owner.refund(newRequestKey(), bill, 1000, "card", " ")), "NOTE_REQUIRED");
  assert.equal(await code(owner.refund(newRequestKey(), bill, 2 * price + 1, "card", "cold")), "INVALID_VALUE");
  assert.equal(await code(waiter.refund(newRequestKey(), bill, 1000, "card", "cold")), "NO_PERMISSION");
  const key = newRequestKey();
  await owner.refund(key, bill, 1000, "card", "cold");
  await owner.refund(key, bill, 1000, "card", "cold");   // a Try again
  assert.equal((await closed()).finalTotal, 2 * price - 1000);
  const b = await balanced();
  assert.deepEqual(b.discount, { type: "amount", value: 1000 }, "the money back is a discount on the bill");
  const open = await bills.openBill(newRequestKey(), null, "takeaway");
  opened.push(open);
  assert.equal(await code(owner.refund(newRequestKey(), open, 1000, "card", "cold")), "INVALID_VALUE", "an open bill gets a discount instead");
});

test("items back: never more than the line had; the discount shrinks with the bill; what was paid above goes back", { skip }, async () => {
  const line = (await ownerBills.bill(bill)).lines[0];
  assert.equal(await code(owner.returnItems(newRequestKey(), bill, [], true, "card", "wrong dish")), "INVALID_VALUE");
  assert.equal(await code(owner.returnItems(newRequestKey(), bill, [{ idLine: line.id, quantity: 3 }], true, "card", "wrong dish")), "INVALID_VALUE");
  assert.equal(await code(owner.returnItems(newRequestKey(), bill, [{ idLine: line.id, quantity: 1 }], true, "card", " ")), "NOTE_REQUIRED");
  await owner.returnItems(newRequestKey(), bill, [{ idLine: line.id, quantity: 1 }], true, "card", "wrong dish");
  const b = await balanced();
  assert.deepEqual(b.lines.map((l) => l.quantity), [1], "the line of two is now one");
  assert.deepEqual(b.discount, { type: "amount", value: 500 }, "half the bill, half the discount");
  assert.equal((await closed()).finalTotal, price - 500);
});

test("a payment saved wrong: the right method and amount; the old row is cancelled once; a gap is written off", { skip }, async () => {
  const pay = () => ownerBills.bill(bill).then((b) => b.money.find((m) => m.type === "payment" && !m.cancelled && !m.isReversal)!);
  const first = await pay();
  assert.equal(await code(waiter.fixPayment(newRequestKey(), first.id, "cash", first.amount, first.amount, "was cash")), "NO_PERMISSION");
  assert.equal(await code(owner.fixPayment(newRequestKey(), first.id, "card", first.amount, first.amount, "nothing")), "INVALID_VALUE", "nothing changes");
  await owner.fixPayment(newRequestKey(), first.id, "transfer", first.amount, first.amount, "was a transfer");
  assert.equal(await code(owner.fixPayment(newRequestKey(), first.id, "cash", first.amount, first.amount, "")), "NOTE_REQUIRED");
  assert.equal(await code(owner.fixPayment(newRequestKey(), first.id, "cash", first.amount, first.amount, "again")), "ALREADY_CANCELLED");
  const second = await pay();
  assert.deepEqual([second.method, second.amount], ["transfer", first.amount]);
  await owner.fixPayment(newRequestKey(), second.id, "transfer", second.amount - 500, second.amount, "500 less on the slip");
  const b = await balanced();
  assert.equal((await pay()).amount, second.amount - 500);
  assert.ok(b.money.some((m) => m.type === "write_off" && m.amount === 500 && !m.cancelled), "the 500 short is written off");
});
