// shared/services/supabase/corrections.int.test.ts — the Corrections service on real rows (NO DUMMY DATA RULE): on the
// development shop PC database Riva's waiter sells two dishes on a takeaway paid by card, and the owner later corrects the
// closed bill as a real complaint goes: money back, one dish returned, and the payment saved with the wrong method and
// amount; after each one the database keeps the bill balanced (CLOSED BILL BALANCE RULE). Money goes back by card, so the
// drawer is never touched. The refusals are tried by Ali, a new hire the owner gives only "take orders" on the Staff page:
// Riva's test waiter holds corrections since 0262 (sql_test/01_two_businesses.sql), so a refusal tried with the waiter
// tested nothing. Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseCorrections } from "./corrections.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseMenu } from "./menu.ts";
import { supabaseCustomers } from "./customers.ts";
import { supabaseExpenses } from "./expenses.ts";
import { supabaseStaff } from "./staff.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { leftToPay, toBase, type BillsDb } from "../bills.ts";
import type { CorrectionsDb, ClosedQuery } from "../corrections.ts";
import type { StaffDb } from "../staff.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
let dev: DevServer, owner: CorrectionsDb, cook: CorrectionsDb, adam: CorrectionsDb, bills: BillsDb, ownerBills: BillsDb, staff: StaffDb;
/** This run's new hire, who may only take orders (a removed person keeps their username, so a name is never used twice). */
const ali = `ali.${Date.now().toString(36)}`, ALI_PASSWORD = "Ali#Cook2026";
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
  staff = supabaseStaff(o, () => {});
  const idAli = await staff.add(ali, ALI_PASSWORD);
  await staff.setPermission(idAli, (await staff.load()).permissions.find((p) => p.code === "take_orders")!.id, true);
  assert.equal(await staff.holds(idAli, "corrections"), false, "the refusals below are tried by someone without corrections");
  cook = supabaseCorrections(await dev.login("riva", ali, ALI_PASSWORD), () => {});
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
      if (!b.isClosed) await ownerBills.close(newRequestKey(), id, leftToPay(b) > 0 ? { way: "write_off", note: "test day ends" } : { way: "none", refundIdCurrency: base });
    }
    const hire = (await staff.load()).staff.find((m) => m.username === ali);
    if (hire) await staff.update(hire, { username: ali, password: null, isActive: false, removed: true });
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
  assert.equal(await code(cook.page(q())), "NO_PERMISSION");
  assert.equal((await adam.page(q())).total, 0);
});

test("money back for a complaint: a why needed, never more than the bill, once per key, never on an open bill", { skip }, async () => {
  assert.equal(await code(owner.refund(newRequestKey(), bill, 1000, "card", base, " ")), "NOTE_REQUIRED");
  assert.equal(await code(owner.refund(newRequestKey(), bill, 2 * price + 1, "card", base, "cold")), "INVALID_VALUE");
  assert.equal(await code(cook.refund(newRequestKey(), bill, 1000, "card", base, "cold")), "NO_PERMISSION");
  const key = newRequestKey();
  assert.deepEqual(await owner.refund(key, bill, 1000, "card", base, "cold"), { amount: 1000, idCurrency: base },
    "it says what to hand over, in the currency chosen (REFUND CURRENCY RULE)");
  await owner.refund(key, bill, 1000, "card", base, "cold");   // a Try again
  assert.equal((await closed()).finalTotal, 2 * price - 1000);
  const b = await balanced();
  assert.deepEqual(b.discount, { type: "amount", value: 1000 }, "the money back is a discount on the bill");
  const open = await bills.openBill(newRequestKey(), null, "takeaway");
  opened.push(open);
  assert.equal(await code(owner.refund(newRequestKey(), open, 1000, "card", base, "cold")), "INVALID_VALUE", "an open bill gets a discount instead");
});

test("items back: never more than the line had; the discount shrinks with the bill; what was paid above goes back", { skip }, async () => {
  const line = (await ownerBills.bill(bill)).lines[0];
  assert.equal(await code(owner.returnItems(newRequestKey(), bill, [], true, "card", base, "wrong dish")), "INVALID_VALUE");
  assert.equal(await code(owner.returnItems(newRequestKey(), bill, [{ idLine: line.id, quantity: 3 }], true, "card", base, "wrong dish")), "INVALID_VALUE");
  assert.equal(await code(owner.returnItems(newRequestKey(), bill, [{ idLine: line.id, quantity: 1 }], true, "card", base, " ")), "NOTE_REQUIRED");
  await owner.returnItems(newRequestKey(), bill, [{ idLine: line.id, quantity: 1 }], true, "card", base, "wrong dish");
  const b = await balanced();
  assert.deepEqual(b.lines.map((l) => l.quantity), [1], "the line of two is now one");
  assert.deepEqual(b.discount, { type: "amount", value: 500 }, "half the bill, half the discount");
  assert.equal((await closed()).finalTotal, price - 500);
});

test("a payment saved wrong: the right method and amount; the old row is cancelled once; a gap is written off", { skip }, async () => {
  const pay = () => ownerBills.bill(bill).then((b) => b.money.find((m) => m.type === "payment" && !m.cancelled && !m.isReversal)!);
  const first = await pay();
  assert.equal(await code(cook.fixPayment(newRequestKey(), first.id, "cash", first.amount, first.amount, base, "was cash")), "NO_PERMISSION");
  assert.equal(await code(owner.fixPayment(newRequestKey(), first.id, "card", first.amount, first.amount, base, "nothing")), "INVALID_VALUE", "nothing changes");
  await owner.fixPayment(newRequestKey(), first.id, "transfer", first.amount, first.amount, base, "was a transfer");
  assert.equal(await code(owner.fixPayment(newRequestKey(), first.id, "cash", first.amount, first.amount, base, "")), "NOTE_REQUIRED");
  assert.equal(await code(owner.fixPayment(newRequestKey(), first.id, "cash", first.amount, first.amount, base, "again")), "ALREADY_CANCELLED");
  const second = await pay();
  assert.deepEqual([second.method, second.amount], ["transfer", first.amount]);
  await owner.fixPayment(newRequestKey(), second.id, "transfer", second.amount - 500, second.amount, base, "500 less on the slip");
  const b = await balanced();
  assert.equal((await pay()).amount, second.amount - 500);
  assert.ok(b.money.some((m) => m.type === "write_off" && m.amount === 500 && !m.cancelled), "the 500 short is written off");
  // today's rate reaches the database (WRONG RATE CORRECTION RULE, 0274): base money has no rate to count again. The rate
  // itself is never changed here, since the development database is shared: sql_test/attack/78 tries a mistyped one
  const third = await pay();
  assert.equal(await code(owner.fixPayment(newRequestKey(), third.id, "transfer", third.amount, third.amount, base, "rate", null, true)), "INVALID_VALUE",
    "base money: nothing to count again");
});

test("money back off the tabs staff leave ticked (SEVERAL ON THE TAB RULE, 0253): an unticked tab stays, the rest goes back by card", { skip }, async () => {
  const customers = supabaseCustomers(await dev.owner(1), () => {});
  const find = async (name: string) => (await customers.list()).find((c) => c.name === name)?.id ?? await customers.findOrAdd(name, null);
  const ali = await find("Tab test Ali"), omar = await find("Tab test Omar");
  const id = await bills.openBill(newRequestKey(), null, "takeaway");
  opened.push(id);
  await bills.send(newRequestKey(), id, [{ idProduct: dish, quantity: 2 }]);
  await ownerBills.pay(newRequestKey(), id, { amount: price, idCurrency: base, method: "card", change: 0 });
  await ownerBills.close(newRequestKey(), id, { way: "split", debts: [{ idCustomer: ali, amount: price - 1000 }, { idCustomer: omar, amount: 1000 }], writeOff: 0, note: "" });
  const onTab = async (who: number) => (await ownerBills.bill(id)).money.filter((m) => m.type === "debt" && m.customer?.id === who).reduce((n, m) => n + m.amount, 0);
  assert.equal(await code(owner.refund(newRequestKey(), id, 1500, "card", base, "cold", [{ idCustomer: omar, amount: 1001 }])), "BILL_CHANGED", "more than Omar owes");
  assert.equal(await code(owner.refund(newRequestKey(), id, 1500, "card", base, "cold", [{ idCustomer: omar, amount: 1600 }])), "INVALID_VALUE", "more than goes back");
  assert.equal(await code(owner.refund(newRequestKey(), id, price + 1, "card", base, "cold", [])), "REFUND_MORE_THAN_PAID", "only the card's money came in");
  // Ali unticked, 500 off Omar's tab: the other 1,000 goes back by card
  await owner.refund(newRequestKey(), id, 1500, "card", base, "cold", [{ idCustomer: omar, amount: 500 }]);
  assert.deepEqual([await onTab(ali), await onTab(omar)], [price - 1000, 500], "Ali's tab stays; 500 came off Omar's");
  const b = await ownerBills.bill(id);
  assert.deepEqual(b.money.filter((m) => m.type === "refund").map((m) => [m.method, m.amount]), [["card", -1000]]);
  assert.equal(b.paid, b.finalTotal, "the closed bill stays balanced");
  // nobody chosen: everyone on the tab, the first put on it first
  await owner.refund(newRequestKey(), id, 300, "card", base, "cold");
  assert.equal(await onTab(ali), price - 1300, "off Ali's tab first");
});

test("fixing a cross-currency cash payment with change updates currency and change in one call (0447)", { skip }, async () => {
  const expenses = supabaseExpenses(await dev.owner(1), () => {});
  const id = await bills.openBill(newRequestKey(), null, "takeaway");
  opened.push(id);
  await bills.send(newRequestKey(), id, [{ idProduct: dish, quantity: 1 }]);
  const before = await ownerBills.bill(id);
  const foreign = before.currencies.find((c) => !c.isBase && before.rates[c.id]);
  assert.ok(foreign, "Riva has a foreign currency with an exchange rate");
  const rateStr = before.rates[foreign.id];
  const rate = Number(rateStr);
  const big = Math.ceil((price + 40000) / rate);
  const bigChange = Math.round((toBase(big, rateStr)! - price) * 1000) / 1000;
  const small = Math.ceil((price + 10000) / rate);
  const smallChange = Math.round((toBase(small, rateStr)! - price) * 1000) / 1000;
  // ensure enough base cash in drawer for the initial change
  await expenses.moveCash(newRequestKey(), bigChange, base, false, "float for cross-currency fix test");
  await ownerBills.close(newRequestKey(), id, { way: "payment", amount: big, idCurrency: foreign.id, method: "cash", change: bigChange, changeIdCurrency: base });

  const livePay = async () => (await ownerBills.bill(id)).money.find((m) => m.type === "payment" && !m.cancelled && !m.isReversal)!;
  const liveChange = async (payId: number) => (await ownerBills.bill(id)).money.filter((m) => m.isChange && !m.cancelled && !m.isReversal && m.idPayment === payId);

  const p1 = await livePay();
  assert.equal(p1.rate, rateStr, "BillMoney includes the saved exchange_rate::text");
  assert.equal((await liveChange(p1.id)).length, 1);

  // Fix $big / -bigChange → $small / -smallChange in one call
  await owner.fixPayment(newRequestKey(), p1.id, "cash", small, p1.amount, foreign.id, "handed smaller note", null, false,
    { paymentIdCurrency: null, changeAmount: smallChange, changeIdCurrency: base, settleWay: null });
  const b2 = await ownerBills.bill(id);
  assert.equal(b2.paid, b2.finalTotal, "closed bill stays balanced");
  const p2 = await livePay();
  assert.deepEqual([p2.amount, p2.currency.id], [small, foreign.id]);
  assert.deepEqual((await liveChange(p2.id)).map((c) => [Math.abs(c.amount), c.currency.id]), [[smallChange, base]]);
  assert.equal(b2.money.filter((m) => m.type === "write_off" || (m.type === "refund" && !m.isChange)).length, 0, "no fake write-off or refund");

  // Fix cash+change → base currency card (clearing change)
  await owner.fixPayment(newRequestKey(), p2.id, "card", price, p2.amount, base, "actually paid base card", null, false,
    { paymentIdCurrency: base, changeAmount: 0, changeIdCurrency: null, settleWay: null });
  const b3 = await ownerBills.bill(id);
  assert.equal(b3.paid, b3.finalTotal, "closed bill stays balanced after switching to card");
  const p3 = await livePay();
  assert.deepEqual([p3.method, p3.amount, p3.currency.id], ["card", price, base]);
  assert.equal((await liveChange(p3.id)).length, 0, "old change row cleared");
});
