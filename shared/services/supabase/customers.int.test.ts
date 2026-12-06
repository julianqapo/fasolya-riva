// shared/services/supabase/customers.int.test.ts — the Customers service on real rows (NO DUMMY DATA RULE): on the development
// shop PC database Riva's waiter sells a dish on a takeaway, the owner closes it on a customer's debt, and the customer
// pays it back in part, in another currency, and the rest is written off, as a real regular's tab goes; the database's
// debt answers. Each run adds its own customer and, at the end, the owner removes them once they owe nothing.
// Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseCustomers } from "./customers.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseMenu } from "./menu.ts";
import { supabaseSettings } from "./settings.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { leftToPay, type BillsDb } from "../bills.ts";
import type { Customer, CustomersDb, CustomerQuery } from "../customers.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now(), name = `Guest ${stamp}`, phone = `07${String(stamp).slice(-9)}`;
let dev: DevServer, owner: CustomersDb, waiter: CustomersDb, adam: CustomersDb, bills: BillsDb, ownerBills: BillsDb;
let base = 0, dish = 0, price = 0, guest = 0;
const opened: number[] = [];
const me = async (db = owner) => (await db.list()).find((c) => c.id === guest) as Customer;
const q = (more: Partial<CustomerQuery> = {}): CustomerQuery => ({ filter: "all", search: String(stamp), sort: "name", descending: false, offset: 0, ...more });

/** A takeaway with one dish, closed by the owner on this customer's debt: what a regular does who pays later. */
async function tab(idCustomer: number) {
  const id = await bills.openBill(newRequestKey(), null, "takeaway");
  opened.push(id);
  await bills.send(newRequestKey(), id, [{ idProduct: dish, quantity: 1 }]);
  await ownerBills.close(newRequestKey(), id, { way: "debt", idCustomer });
  return id;
}
/** What the owner does at the end: writes off what the customer still owes, with a note, then removes them. */
async function clear(c: Customer) {
  for (const d of await owner.debts(c.id)) await owner.writeOff(newRequestKey(), c.id, d.idBill, d.owed, "test day ends");
  await owner.update(c, { name: c.name, phone: c.phone, note: c.note, isActive: c.isActive, removed: true });
}

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const o = await dev.owner(1), w = await dev.waiter("riva");
  owner = supabaseCustomers(o, () => {});
  waiter = supabaseCustomers(w, () => {});
  adam = supabaseCustomers(await dev.owner(2), () => {});
  bills = supabaseBills(w, () => {});
  ownerBills = supabaseBills(o, () => {});
  // a run that stopped halfway left its customer
  for (const c of (await owner.list()).filter((x) => /^Guest \d+$/.test(x.name))) await clear(c);
  base = (await owner.currencies()).find((c) => c.isBase)!.id;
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
    if (guest) await clear(await me());
  } finally { await dev.close(); }
});

test("a customer: found again by their phone, a name needed, never seen by Adam", { skip }, async () => {
  assert.equal(await code(owner.findOrAdd("  ", null)), "INVALID_VALUE");
  guest = await owner.findOrAdd(name, phone);
  assert.equal(await owner.findOrAdd("Someone else", phone), guest, "the same phone is the same person");
  assert.equal(await code(waiter.findOrAdd("Someone else", phone)), "NO_PERMISSION", "Riva's waiter has no manage_customers");
  // CUSTOMER NAME RULE: the same name in other capitals is refused, a new one or a rename, and no number is added
  assert.equal(await code(owner.findOrAdd(` ${name.toUpperCase()} `, null)), "CUSTOMER_NAME_TAKEN", "a second customer with this name");
  const twin = await owner.findOrAdd(`${name} Saleh`, null);
  const t = (await owner.list()).find((c) => c.id === twin)!;
  assert.equal(t.name, `${name} Saleh`, "the full name, as typed");
  assert.equal(await code(owner.update(t, { name: name.toLowerCase(), phone: null, note: null, isActive: true, removed: false })), "CUSTOMER_NAME_TAKEN", "a rename to a name in use");
  await owner.update(t, { name: t.name, phone: null, note: null, isActive: false, removed: true });
  assert.deepEqual([(await me()).name, (await me()).phone, (await me()).debt], [name, phone, 0]);
  assert.equal((await adam.list()).some((c) => c.id === guest), false);
  await owner.update(await me(), { name, phone, note: "Likes it spicy", isActive: true, removed: false });
  assert.equal((await me()).note, "Likes it spicy");
});

test("a bill closed on a debt: the customer owes it, and is never removed while they do", { skip }, async () => {
  const bill = await tab(guest);
  assert.deepEqual((await owner.debts(guest)).map((d) => [d.idBill, d.owed]), [[bill, price]]);
  assert.equal((await me()).debt, price);
  assert.equal(await code(owner.update(await me(), { name, phone, note: null, isActive: true, removed: true })), "CUSTOMER_HAS_DEBT");
});

test("paying back: per bill, never above what is owed, once per key; another currency at the owner's rate; a write-off needs a note", { skip }, async () => {
  const [{ idBill }] = await owner.debts(guest);
  assert.equal(await code(owner.payDebt(newRequestKey(), guest, idBill, price + 1, base, "cash")), "DEBT_OVERPAY");
  assert.equal(await code(owner.payDebt(newRequestKey(), guest, idBill, 0, base, "cash")), "NEGATIVE_VALUE");
  const key = newRequestKey();
  await owner.payDebt(key, guest, idBill, price - 2000, base, "cash");
  await owner.payDebt(key, guest, idBill, price - 2000, base, "cash");   // a Try again
  assert.equal((await me()).debt, 2000);
  // another currency the owner set a rate for: what it is worth in the base comes off
  const s = await supabaseSettings(await dev.owner(1), () => {}).currencies();
  const b = s.find((c) => c.isBase)!, other = s.find((c) => !c.isBase && c.isActive && c.rate !== null);
  assert.ok(other, "Riva takes a second currency with a rate (USD)");
  const amount = 10 ** other.decimals / 2;   // half of one
  const worth = (amount / 10 ** other.decimals) * other.rate! * 10 ** b.decimals;
  assert.ok(worth < 2000, `half a ${other.code} is under what is still owed`);
  await owner.payDebt(newRequestKey(), guest, idBill, amount, other.id, "cash");
  assert.ok(Math.abs((await me()).debt - (2000 - worth)) <= 1, `${other.code} at ${other.rate}`);
  const left = (await me()).debt;
  assert.equal(await code(owner.writeOff(newRequestKey(), guest, idBill, left, " ")), "NOTE_REQUIRED");
  assert.equal(await code(waiter.writeOff(newRequestKey(), guest, idBill, left, "moved away")), "NO_PERMISSION");
  await owner.writeOff(newRequestKey(), guest, idBill, left, "moved away");
  assert.equal((await me()).debt, 0);
  assert.deepEqual(await owner.debts(guest), []);
});

test("the table: filtered, searched, sorted and counted by the database, with what everyone shown owes together", { skip }, async () => {
  await tab(guest);
  const mine = await owner.page(q());
  assert.deepEqual([mine.total, mine.rows[0]?.id, mine.owed, mine.counts.owe], [1, guest, price, 1]);
  assert.equal((await owner.page(q({ filter: "off" }))).total, 0);
  const all = await owner.page(q({ search: "", sort: "debt", descending: true }));
  assert.ok(all.rows.every((c, i, a) => i === 0 || a[i - 1].debt >= c.debt), "largest debt first");
  assert.equal(all.rows.length, Math.min(50, all.total));
  assert.equal(all.counts.all >= all.counts.owe, true);
});
