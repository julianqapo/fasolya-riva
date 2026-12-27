// shared/services/supabase/bills.int.test.ts — the Floor, Bill and Kitchen service on real rows (NO DUMMY DATA RULE): Riva's
// waiter works real tables on the development shop PC database as a real evening goes (open, send, pay, discount, cancel,
// "wants bill", move, close) and the kitchen marks dishes done; the database's rules answer. The test's tables (91–93) are
// made once by the owner and kept, like real tables; every bill a run opens it closes. Prices are read from the menu,
// never assumed. Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { boughtProduct } from "./bought-product.int.ts";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseMenu } from "./menu.ts";
import { supabaseCustomers } from "./customers.ts";
import { supabasePrinters } from "./printers.ts";
import { supabaseSuppliers } from "./suppliers.ts";
import { supabaseStaff } from "./staff.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { leftToPay, toBase, type BillsDb, type Place } from "../bills.ts";
import type { MenuDb } from "../menu.ts";
import type { PrintersDb } from "../printers.ts";
import type { SuppliersDb } from "../suppliers.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
let dev: DevServer, waiter: BillsDb, cashier: BillsDb, owner: BillsDb, menu: MenuDb, adam: BillsDb, printers: PrintersDb, suppliers: SuppliersDb, idCustomer = 0;
let base = 0, burger = 0, price = 0;
const places: Record<number, Place> = {};
const opened: number[] = [];   // every bill this run opens, closed in after()
const open = async (place: number | null) => { const id = await waiter.openBill(newRequestKey(), place, place === null ? "takeaway" : "on_site"); opened.push(id); return id; };
const freeTable = async (n: number) => { for (const b of (await owner.floor()).bills.filter((x) => x.idPlace === places[n].id)) await settle(b.id); };
/** Ends a bill as the owner would at the end of the evening: whatever is still owed is written off with a note. */
const settle = async (id: number) => {
  const b = await owner.bill(id);
  if (b.isClosed) return;
  await owner.close(newRequestKey(), id, leftToPay(b) > 0 ? { way: "write_off", note: "test evening ends" } : { way: "none", refundIdCurrency: base });
};

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const w = await dev.waiter("riva"), o = await dev.owner(1);
  waiter = supabaseBills(w, () => {});
  owner = supabaseBills(o, () => {});
  menu = supabaseMenu(o, () => {});
  printers = supabasePrinters(o, () => {});
  suppliers = supabaseSuppliers(o, () => {});
  adam = supabaseBills(await dev.owner(2), () => {});
  // this run's new hire, who takes orders and payments but never "corrections". Why not the waiter: the test businesses
  // give it "corrections" (0262), which since 0261 also writes off a bill (ONE WRITE-OFF PERMISSION RULE)
  const staff = supabaseStaff(o, () => {}), hire = `cashier.${Date.now().toString(36)}`, HIRE_PASSWORD = "Cash#Desk2026";
  const idHire = await staff.add(hire, HIRE_PASSWORD), { permissions } = await staff.load();
  for (const c of ["take_orders", "take_payment"]) await staff.setPermission(idHire, permissions.find((p) => p.code === c)!.id, true);
  assert.equal(await staff.holds(idHire, "corrections"), false, "the write-off refusals below are tried by someone without corrections");
  cashier = supabaseBills(await dev.login("riva", hire, HIRE_PASSWORD), () => {});
  // one "Split test" customer for every run: a second with the same name is refused (CUSTOMER NAME RULE)
  const customers = supabaseCustomers(o, () => {});
  idCustomer = (await customers.list()).find((c) => c.name === "Split test")?.id ?? await customers.findOrAdd("Split test", null);
  const floor = await owner.floor();
  base = floor.base.id;
  for (const n of [91, 92, 93]) {
    const p = floor.places.find((x) => x.number === n && x.label === null);
    places[n] = p ?? { id: await owner.addPlace(newRequestKey(), n, null), number: n, label: null, available: true };
    if (!places[n].available) await owner.updatePlace(places[n], { number: n, label: null, available: true, removed: false });
    await freeTable(n);   // a run that stopped halfway left a bill open
  }
  const d = await menu.load();
  const b = d.products.find((p) => p.isPrepared && p.isActive && p.price !== null && p.price > 0)!;   // a kitchen dish on sale
  burger = b.id; price = b.price!;
});
after(async () => {
  if (skip) return;
  try { for (const id of opened) await settle(id); } finally { await dev.close(); }
});

test("one open bill per table: a second open lands on it; a closed table is refused; a table number is used once", { skip }, async () => {
  const a = await open(places[91].id);
  assert.equal(await waiter.openBill(newRequestKey(), places[91].id, "on_site"), a, "two waiters at the same table");
  assert.equal(await code(owner.updatePlace(places[91], { number: 91, label: null, available: false, removed: false })), "PLACE_TAKEN");
  await owner.updatePlace(places[92], { number: 92, label: null, available: false, removed: false });
  assert.equal(await code(open(places[92].id)), "PLACE_UNAVAILABLE");
  await owner.updatePlace(places[92], { number: 92, label: null, available: true, removed: false });
  assert.equal(await code(owner.addPlace(newRequestKey(), 91, null)), "PLACE_NUMBER_TAKEN");
  assert.equal(await code(waiter.addPlace(newRequestKey(), 94, null)), "NO_PERMISSION");
  assert.equal((await adam.floor()).bills.some((b) => b.id === a), false, "Adam never sees Riva's bill");
});

test("send: every item at its own price, a Try again counted once; a product not in stock refuses the whole send", { skip }, async () => {
  const id = await open(places[91].id);
  // the owner adds a bottled drink with a price but nothing in stock yet
  const sec = (await menu.load()).sections[0].id;
  const empty = (await boughtProduct(await dev.owner(1), sec, { en: `Ayran ${Date.now()}` }, "piece")).id;   // on a paper, none left (0357)
  await menu.setPrice(empty, 1000);
  try {
    assert.equal(await code(waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 1 }, { idProduct: empty, quantity: 1 }])), "INSUFFICIENT_STOCK");
    assert.equal((await waiter.bill(id)).lines.length, 0, "nothing saved");
  } finally {
    await menu.removeProduct((await menu.load()).products.find((p) => p.id === empty)!);   // never sold: the owner takes it off
  }
  const key = newRequestKey(), lines = [{ idProduct: burger, quantity: 2, note: " No salt " }];
  await waiter.send(key, id, lines);
  await waiter.send(key, id, lines);
  const b = await waiter.bill(id);
  assert.equal(b.lines.length, 1);
  assert.deepEqual([b.lines[0].quantity, b.lines[0].price, b.lines[0].note], [2, price, "No salt"]);
  assert.equal(b.finalTotal, 2 * price);
});

test("a sale taken from two batches is one line with its full quantity, on the bill and in the kitchen (SPLIT-PRINTING RULE)", { skip }, async () => {
  // the owner keeps a bottled drink and its supplier for this test, like real ones; each run receives two batches of it
  const d = await menu.load();
  const kept = d.products.find((p) => p.name.en === "Split test cola" && p.isActive);
  const cola = kept?.id ?? (await boughtProduct(await dev.owner(1), d.sections[0].id, { en: "Split test cola" }, "piece")).id;
  if (kept?.price !== 1000) await menu.setPrice(cola, 1000);
  const s = (await suppliers.page({ search: "Split test supplier", sort: "name", descending: false, offset: 0 })).rows
    .find((x) => x.name === "Split test supplier")?.id
    ?? await suppliers.addSupplier(newRequestKey(), "Split test supplier", null);
  const tomorrow = new Date(Date.now() + 86_400_000).toISOString().slice(0, 10);
  await suppliers.addInvoiceWithStock(newRequestKey(), s, base, null, [
    { product: { id: cola }, quantity: 2, total: 1000, expiry: tomorrow, barcode: null },   // sold first: it expires first (FEFO)
    { product: { id: cola }, quantity: 3, total: 1500, expiry: null, barcode: null },
  ]);
  const id = await open(null);
  await waiter.send(newRequestKey(), id, [{ idProduct: cola, quantity: 4 }]);
  const b = await waiter.bill(id);
  assert.deepEqual(b.lines.map((l) => l.quantity), [4], "one line of 4, not the first batch's 2 (before 0249's fix)");
  assert.equal(b.finalTotal, 4000, "the bill charges the same 4");
  assert.equal((await waiter.kitchen()).find((l) => l.id === b.lines[0].id)?.quantity, 4, "the kitchen sees 4");
});

test("the kitchen sees the items not done yet, oldest first; done takes one off", { skip }, async () => {
  const line = (await waiter.bill((await waiter.floor()).bills.find((b) => b.idPlace === places[91].id)!.id)).lines[0];
  const k = await waiter.kitchen();
  assert.ok(k.some((l) => l.id === line.id));
  assert.ok(k.every((l, i) => i === 0 || l.createdAt >= k[i - 1].createdAt));
  await waiter.setDone(line.id, true);
  assert.equal((await waiter.kitchen()).some((l) => l.id === line.id), false);
});

test("payments: change only in cash; closing only when settled exactly; a write-off needs a note; a closed bill takes nothing", { skip }, async () => {
  const id = (await waiter.floor()).bills.find((b) => b.idPlace === places[91].id)!.id;
  const due = (await waiter.bill(id)).finalTotal;
  assert.equal(await code(waiter.pay(newRequestKey(), id, { amount: due, idCurrency: base, method: "card", change: 1000 })), "CHANGE_NEEDS_CASH");
  await waiter.pay(newRequestKey(), id, { amount: due - 4000, idCurrency: base, method: "cash", change: 0 });
  assert.equal(leftToPay(await waiter.bill(id)), 4000);
  assert.equal(await code(waiter.close(newRequestKey(), id, { way: "none", refundIdCurrency: base })), "INVALID_VALUE", "something is owed: choose how");
  assert.equal(await code(waiter.close(newRequestKey(), id, { way: "payment", amount: 3000, idCurrency: base, method: "cash", change: 0 })), "BILL_UNPAID");
  assert.equal(await code(cashier.close(newRequestKey(), id, { way: "write_off", note: "on the house" })), "NO_PERMISSION", "writing off needs corrections");
  assert.equal(await code(owner.close(newRequestKey(), id, { way: "write_off", note: " " })), "NOTE_REQUIRED");
  await waiter.close(newRequestKey(), id, { way: "payment", amount: 5000, idCurrency: base, method: "cash", change: 1000 });
  assert.equal((await waiter.bill(id)).isClosed, true);
  assert.equal(await code(waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 1 }])), "BILL_CLOSED");
});

test("a discount takes money off (a percent may have decimals); a cancelled payment counts no more; a cancelled line leaves the bill", { skip }, async () => {
  const id = await open(places[92].id);
  await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 1 }]);
  await waiter.setDiscount(id, { type: "percent", value: 10 });
  assert.equal((await waiter.bill(id)).finalTotal, Math.round(price * 0.9));
  assert.equal(await code(waiter.setDiscount(id, { type: "percent", value: 120 })), "INVALID_VALUE");
  // a percent may have decimals (MONEY IS A NUMBER RULE): 12.5% takes 12.5% off, rounded to 3 decimals as discount_applied does
  await waiter.setDiscount(id, { type: "percent", value: 12.5 });
  assert.equal((await waiter.bill(id)).finalTotal, Math.round((price - Math.round(price * 0.125 * 1000) / 1000) * 1000) / 1000);
  assert.equal(await code(waiter.setDiscount(id, { type: "percent", value: 12.5005 })), "AMOUNT_DECIMALS", "more than 3 decimals");
  const offKey = newRequestKey();
  await waiter.removeDiscount(offKey, id);
  // "Try again" with the same key after a lost reply: the first result, never "no discount" (0251)
  await waiter.removeDiscount(offKey, id);
  assert.equal(await code(waiter.removeDiscount(newRequestKey(), id)), "NOT_FOUND", "a new tap: no discount left");
  assert.equal((await waiter.bill(id)).finalTotal, price);
  await waiter.pay(newRequestKey(), id, { amount: 1000, idCurrency: base, method: "cash", change: 0 });
  const pay = (await waiter.bill(id)).money.find((m) => !m.isReversal)!;
  const cancelKey = newRequestKey();
  await waiter.cancelMoney(cancelKey, pay.id, "typed twice");
  assert.equal((await waiter.bill(id)).paid, 0);
  // "Try again" with the same key after a lost reply: the first result, never "Already cancelled", nothing saved again (0231)
  await waiter.cancelMoney(cancelKey, pay.id, "typed twice");
  assert.equal((await waiter.bill(id)).money.filter((m) => m.isReversal).length, 1, "one cancellation row");
  assert.equal(await code(waiter.cancelMoney(newRequestKey(), pay.id, "")), "ALREADY_CANCELLED");
  const l = (await waiter.bill(id)).lines[0];
  const lineKey = newRequestKey();
  await waiter.cancelLine(lineKey, l.id, false);
  // "Try again" with the same key: the first result, never "cancelled on another device" (0251)
  await waiter.cancelLine(lineKey, l.id, false);
  assert.equal(await code(waiter.cancelLine(lineKey, l.id, true)), "REQUEST_KEY_REUSED", "the same key, now wasted: not saved twice");
  assert.equal(await code(waiter.cancelLine(newRequestKey(), l.id, false)), "LINE_ALREADY_CANCELLED", "another tablet's tap");
  assert.equal((await waiter.bill(id)).finalTotal, 0);
});

test("wants bill: on and off, asking again keeps the first time; a bill that is not there is NOT_FOUND", { skip }, async () => {
  const id = (await waiter.floor()).bills.find((b) => b.idPlace === places[92].id)!.id;
  await waiter.requestBill(id, true);
  const first = (await waiter.floor()).bills.find((b) => b.id === id)!.billRequestedAt;
  assert.ok(first);
  await waiter.requestBill(id, true);
  assert.deepEqual((await waiter.floor()).bills.find((b) => b.id === id)!.billRequestedAt, first);
  await waiter.requestBill(id, false);
  assert.equal((await waiter.floor()).bills.find((b) => b.id === id)!.billRequestedAt, null);
  assert.equal(await code(waiter.requestBill(999999999, true)), "NOT_FOUND");
});

test("Print: the bill again while open, the receipt once paid; no bills printer, a bill not there and Adam are refused", { skip }, async () => {
  const BILLS = "net:00:11:62:0a:0b:0d", byName = { sort: "name", descending: false, offset: 0 } as const;
  const before = (await printers.page(byName)).rows.find((r) => r.printsBills && r.hardwareId !== BILLS);   // put back at the end
  const left = (await printers.page(byName)).rows.find((r) => r.hardwareId === BILLS);
  if (left) await printers.forget(left.id);   // a run that stopped halfway
  if (before) await printers.save(before.hardwareId, before.name, before.paperMm, false);
  const id = await open(places[93].id);
  try {
    await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 1 }]);
    assert.equal(await code(waiter.printBill(id)), "NO_BILL_PRINTER", "no printer prints bills yet");
    await printers.save(BILLS, "Bills test printer", 80, true);
    assert.equal(await waiter.printBill(id), "bill");
    assert.equal(await waiter.printBill(id), "bill", "a Try again asks once more, no harm");
    assert.equal(await code(waiter.printBill(999999999)), "NOT_FOUND");
    assert.equal(await code(adam.printBill(id)), "NOT_FOUND", "Adam's bill with this number is not Riva's");
    await settle(id);
    assert.equal(await waiter.printBill(id), "receipt");
  } finally {
    const mine = (await printers.page(byName)).rows.find((r) => r.hardwareId === BILLS);
    if (mine) await printers.forget(mine.id);
    if (before) await printers.save(before.hardwareId, before.name, before.paperMm, true);
  }
});

test("move: to a free table only; a taken or missing one is refused; a takeaway has no table; a retry changes nothing", { skip }, async () => {
  const id = (await waiter.floor()).bills.find((b) => b.idPlace === places[92].id)!.id;
  await open(places[93].id);
  assert.equal(await code(waiter.moveBill(id, places[93].id)), "PLACE_TAKEN");
  assert.equal(await code(waiter.moveBill(id, 999999999)), "NOT_FOUND");
  await freeTable(91);
  const takeaway = await open(null);
  assert.equal(await code(waiter.moveBill(takeaway, places[91].id)), "ORDER_TYPE_NOT_ALLOWED");
  await waiter.moveBill(id, places[91].id);
  await waiter.moveBill(id, places[91].id);
  assert.equal((await waiter.floor()).bills.find((b) => b.id === id)!.idPlace, places[91].id);
});

test("change with a tip: 1,000 back, the rest of the extra a tip; the bill is paid exactly", { skip }, async () => {
  const id = await open(null);
  await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 1 }]);
  await waiter.pay(newRequestKey(), id, { amount: price + 3000, idCurrency: base, method: "cash", change: 1000, changeIdCurrency: base, keepChange: true });
  const b = await waiter.bill(id);
  assert.equal(b.paid, price, "the payment covers the bill");
  assert.deepEqual(b.money.filter((m) => m.type === "tip").map((m) => m.amount), [2000], "3,000 extra, 1,000 back: a 2,000 tip");
  assert.equal(await code(waiter.pay(newRequestKey(), id, { amount: 2000, idCurrency: base, method: "cash", change: 500, keepChange: true })),
    "INVALID_VALUE", "nothing left: no change out of a tip");
  await waiter.close(newRequestKey(), id, { way: "none", refundIdCurrency: base });
});

test("closing with a mix: a payment, then part on a customer's debt and part written off, exactly what is left", { skip }, async () => {
  const id = await open(null);
  await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 3 }]);
  await waiter.pay(newRequestKey(), id, { amount: price * 3 - 3000, idCurrency: base, method: "card", change: 0 });
  assert.equal(leftToPay(await waiter.bill(id)), 3000);
  const split = (debt: number, writeOff: number, note = "waited too long") => ({ way: "split" as const, debts: [{ idCustomer, amount: debt }], writeOff, note });
  assert.equal(await code(owner.close(newRequestKey(), id, split(2500, 1000))), "BILL_UNPAID", "more than is left");
  assert.equal(await code(owner.close(newRequestKey(), id, split(1000, 1000))), "BILL_UNPAID", "less than is left");
  assert.equal(await code(cashier.close(newRequestKey(), id, split(2000, 1000))), "NO_PERMISSION", "writing off needs corrections");
  assert.equal(await code(owner.close(newRequestKey(), id, split(2000, 1000, " "))), "NOTE_REQUIRED");
  await owner.close(newRequestKey(), id, split(2000, 1000));
  const b = await owner.bill(id);
  assert.equal(b.isClosed, true);
  assert.deepEqual(b.money.filter((m) => m.type === "debt" || m.type === "write_off").map((m) => `${m.type}:${m.amount}`), ["debt:2000", "write_off:1000"]);
});

test("several people on the tab (SEVERAL ON THE TAB RULE, 0253): each takes a part, together with the write-off exactly what is left", { skip }, async () => {
  const customers = supabaseCustomers(await dev.owner(), () => {});
  const other = (await customers.list()).find((c) => c.name === "Split test 2")?.id ?? await customers.findOrAdd("Split test 2", null);
  const id = await open(null);
  await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 2 }]);
  const total = price * 2;
  const two = (a: number, b: number) => ({ way: "split" as const, debts: [{ idCustomer, amount: a }, { idCustomer: other, amount: b }], writeOff: 0, note: "" });
  assert.equal(await code(owner.close(newRequestKey(), id, two(total - 1000, 500))), "BILL_UNPAID", "the parts are less than is left");
  assert.equal(await code(owner.close(newRequestKey(), id, { way: "split", debts: [{ idCustomer, amount: 1000 }, { idCustomer, amount: total - 1000 }],
    writeOff: 0, note: "" })), "INVALID_VALUE", "one person twice");
  await owner.close(newRequestKey(), id, two(total - 1000, 1000));
  const b = await owner.bill(id);
  assert.equal(b.isClosed, true);
  assert.deepEqual(b.money.filter((m) => m.type === "debt").map((m) => [m.customer?.id, m.amount]), [[idCustomer, total - 1000], [other, 1000]],
    "one debt row each, named on the bill");
});

test("closing with a debt typed: the payment pays the share left, its extra a tip or part back; a stale share is BILL_CHANGED", { skip }, async () => {
  const id = await open(null);
  await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 3 }]);
  const total = price * 3;
  const debt = 2000, share = total - debt;
  // Sara hands 3,000 over her share and says keep the change: her share is paid, 3,000 is the tip, Omar's 2,000 still due
  await owner.pay(newRequestKey(), id, { amount: share + 3000, idCurrency: base, method: "cash", change: 0, keepChange: true, payFor: share });
  let b = await owner.bill(id);
  assert.equal(leftToPay(b), debt, "only the debt's part is left");
  assert.deepEqual(b.money.filter((m) => m.type === "tip").map((m) => m.amount), [3000]);
  // a share bigger than is left now (another tablet paid meanwhile) is refused, and nothing is saved
  assert.equal(await code(owner.pay(newRequestKey(), id, { amount: 5000, idCurrency: base, method: "cash", change: 0, keepChange: true, payFor: debt + 1 })),
    "BILL_CHANGED");
  b = await owner.bill(id);
  assert.equal(leftToPay(b), debt, "the refused payment saved nothing");
  await owner.close(newRequestKey(), id, { way: "split", debts: [{ idCustomer, amount: debt }], writeOff: 0, note: "" });
  assert.equal((await owner.bill(id)).isClosed, true, "the debt closes it exactly");
});

test("a plain payment typed on an old screen is refused, and nothing is saved; on the bill as it is now it is saved", { skip }, async () => {
  const id = await open(null);
  await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 5 }]);
  const total = price * 5, first = price * 2;
  await owner.pay(newRequestKey(), id, { amount: first, idCurrency: base, method: "cash", change: 0, payFor: total });   // part of it
  // the window still shows the whole total (the bill could not be read back): Omar hands all of it over
  assert.equal(await code(owner.pay(newRequestKey(), id, { amount: total, idCurrency: base, method: "cash", change: 0, payFor: total })), "BILL_CHANGED");
  let b = await owner.bill(id);
  assert.equal(b.paid, first, "only the first payment");
  assert.equal(b.money.length, 1);
  await owner.pay(newRequestKey(), id, { amount: total - first, idCurrency: base, method: "cash", change: 0, payFor: total - first });
  b = await owner.bill(id);
  assert.deepEqual([b.paid, leftToPay(b), b.money.map((m) => m.type)], [total, 0, ["payment", "payment"]], "paid exactly, no tip");
  await owner.close(newRequestKey(), id, { way: "none", refundIdCurrency: base });
});

test("closing with a payment typed on an old screen is refused (BILL_CHANGED), saving no tip; on the current balance it closes", { skip }, async () => {
  const id = await open(null);
  await waiter.send(newRequestKey(), id, [{ idProduct: burger, quantity: 5 }]);
  const total = price * 5, first = price * 2;
  await owner.pay(newRequestKey(), id, { amount: first, idCurrency: base, method: "cash", change: 0, payFor: total });
  // another tablet still shows the whole total and closes with keepChange: refused, no tip saved, bill stays open
  assert.equal(await code(owner.close(newRequestKey(), id, { way: "payment", amount: total, idCurrency: base, method: "cash", change: 0,
    keepChange: true, payFor: total })), "BILL_CHANGED");
  let b = await owner.bill(id);
  assert.deepEqual([b.isClosed, b.paid, b.money.map((m) => m.type)], [false, first, ["payment"]], "nothing saved on refusal");
  await owner.close(newRequestKey(), id, { way: "payment", amount: total - first, idCurrency: base, method: "cash", change: 0, payFor: total - first });
  b = await owner.bill(id);
  assert.deepEqual([b.isClosed, b.paid, leftToPay(b)], [true, total, 0], "closed cleanly for the current balance");
});

test("the extra on screen is the database's own: toBase gives what fn_to_base gives, digit for digit, and rates come as exact text", { skip }, async () => {
  // awkward rates (16+ digits, halves, a currency worth less than the base) and amounts, against the database itself
  const cases: [number, string][] = [[30, "1309.983333333333333"], [39300, "0.000763358778626"], [0.001, "0.5"], [0.003, "0.5"],
    [12, "1310"], [999.99, "1234.567890123456789"], [7, "0.000000000000001"], [10.25, "1310"]];
  for (let i = 0; i < 300; i++) {   // and many more, made at random each run: amounts with up to 3 decimals
    const whole = String(Math.floor(Math.random() * 100000)), frac = String(Math.floor(Math.random() * 1e15)).padStart(15, "0");
    cases.push([Math.floor(Math.random() * 1e7) / 10 ** Math.floor(Math.random() * 4), `${whole}.${frac}`]);
  }
  const { rows: db } = await dev.admin.query<{ v: string }>(
    `SELECT public.fn_to_base(a, r::numeric)::text AS v FROM unnest($1::numeric[], $2::text[]) WITH ORDINALITY u(a, r, n) ORDER BY n`,
    [cases.map((c) => String(c[0])), cases.map((c) => c[1])]);
  cases.forEach((c, i) => assert.equal(toBase(...c), Number(db[i].v), `${c[0]} at ${c[1]}`));
  // the bill carries each rate exactly as saved
  const id = await open(null);
  const b = await waiter.bill(id);
  const { rows: saved } = await dev.admin.query<{ id: string; rate: string }>(
    "SELECT id_currency_from::text AS id, rate::text AS rate FROM public.exchange_rate WHERE id_business = 1 AND id_currency_to = $1", [b.base.id]);
  for (const r of saved) assert.equal(b.rates[Number(r.id)], r.rate, "the rate as the database holds it");
  assert.ok(saved.length > 0, "Riva has a rate to check");
});
