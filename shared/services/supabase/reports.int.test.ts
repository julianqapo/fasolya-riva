// shared/services/supabase/reports.int.test.ts — the Reports service on real rows (NO DUMMY DATA RULE): on the development
// shop PC database Riva's waiter sells a dish with a discount, paid in cash, opens a bill by mistake and closes it empty, and
// the owner puts another dish on a customer's tab; the report must count exactly what changed: one sale (never the empty
// bill), its discount, the cash in the drawer and the customer's debt; a bill counts when it was paid, not opened. The run removes its customer at the end.
// Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseReports } from "./reports.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseMenu } from "./menu.ts";
import { supabaseCustomers } from "./customers.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { leftToPay, type BillsDb } from "../bills.ts";
import type { ReportsDb } from "../reports.ts";
import type { Customer, CustomersDb } from "../customers.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now();
let dev: DevServer, owner: ReportsDb, waiter: ReportsDb, bills: BillsDb, ownerBills: BillsDb, customers: CustomersDb;
let base = 0, dish = 0, price = 0, guest = 0;
const opened: number[] = [];
const baseTotals = async () => (await owner.load(new Date())).totals.find((t) => t.currency.isBase)!;
const open = async () => { const id = await bills.openBill(newRequestKey(), null, "takeaway"); opened.push(id); return id; };
async function clear(c: Customer) {
  for (const d of await customers.debts(c.id)) await customers.writeOff(newRequestKey(), c.id, d.idBill, d.owed, "test day ends");
  await customers.update(c, { name: c.name, phone: c.phone, note: c.note, isActive: c.isActive, removed: true });
}

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const o = await dev.owner(1), w = await dev.waiter("riva");
  owner = supabaseReports(o, () => {});
  waiter = supabaseReports(w, () => {});
  bills = supabaseBills(w, () => {});
  ownerBills = supabaseBills(o, () => {});
  customers = supabaseCustomers(o, () => {});
  // a run that stopped halfway left its customer
  for (const c of (await customers.list()).filter((x) => /^Report guest \d+$/.test(x.name))) await clear(c);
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
    const c = (await customers.list()).find((x) => x.id === guest);
    if (c) await clear(c);
  } finally { await dev.close(); }
});

test("sales count each bill that had something on it, its discount, and the cash it brought; never an empty bill", { skip }, async () => {
  const from = new Date();   // the database and this test read the same clock
  const cash = (await baseTotals()).balance;
  const sale = await open();
  await bills.send(newRequestKey(), sale, [{ idProduct: dish, quantity: 1 }]);
  await bills.setDiscount(sale, { type: "amount", value: 1000 });
  await bills.close(newRequestKey(), sale, { way: "payment", amount: price - 1000, idCurrency: base, method: "cash", change: 0 });
  await bills.close(newRequestKey(), await open(), { way: "none", refundIdCurrency: base });   // opened by mistake
  const r = await owner.load(from);
  assert.deepEqual(r.sales, { bills: 1, total: price - 1000, discounts: 1000 });
  assert.equal(r.base.id, base);
  assert.equal((await baseTotals()).balance, cash + price - 1000, "the cash is in the drawer");
});

test("a bill counts in the period it was paid, not the one it was opened in", { skip }, async () => {
  // table 4 sits down at 23:40 and pays at 00:20: the new day's sales hold it, the day before does not
  const late = await open();
  await bills.send(newRequestKey(), late, [{ idProduct: dish, quantity: 1 }]);
  const paidBefore = await open();
  await bills.send(newRequestKey(), paidBefore, [{ idProduct: dish, quantity: 1 }]);
  await bills.close(newRequestKey(), paidBefore, { way: "payment", amount: price, idCurrency: base, method: "cash", change: 0 });
  const midnight = new Date();
  await bills.close(newRequestKey(), late, { way: "payment", amount: price, idCurrency: base, method: "cash", change: 0 });
  assert.deepEqual((await owner.load(midnight)).sales, { bills: 1, total: price, discounts: 0 },
    "the bill paid after midnight, opened before it; never the one paid before it");
});

test("a dish on a customer's tab adds to what customers owe, and to how many owe", { skip }, async () => {
  const before = await owner.load(new Date());
  const t = before.totals.find((x) => x.currency.isBase)!;
  guest = await customers.findOrAdd(`Report guest ${stamp}`, null);
  const id = await open();
  await bills.send(newRequestKey(), id, [{ idProduct: dish, quantity: 1 }]);
  await ownerBills.close(newRequestKey(), id, { way: "debt", idCustomer: guest });
  const now = await owner.load(new Date());
  assert.equal(now.totals.find((x) => x.currency.isBase)!.customerDebt, t.customerDebt + price);
  assert.equal(now.customersOwing, before.customersOwing! + 1);
  assert.equal(now.totals[0].currency.isBase, true, "the base currency first");
});

test("month-ends: only for the owner and view_reports, counted by the database", { skip }, async () => {
  const p = await owner.months({ sort: "month", descending: true, offset: 0 });
  const n = Number((await dev.admin.query("SELECT count(*) AS n FROM public.monthly_business_summary_snapshot WHERE id_business = 1")).rows[0].n);
  assert.equal(p.total, n);
  assert.equal(p.rows.length, Math.min(50, n));
  assert.ok(p.rows.every((m, i, a) => i === 0 || a[i - 1].month >= m.month), "newest first");
  assert.equal(await code(waiter.months({ sort: "month", descending: true, offset: 0 })), "NO_PERMISSION");
});
