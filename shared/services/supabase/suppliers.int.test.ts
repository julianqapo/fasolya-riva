// shared/services/supabase/suppliers.int.test.ts — the Suppliers service on real rows (NO DUMMY DATA RULE): Riva's owner adds
// a supplier on the development shop PC database, opens an invoice, receives stock on it from the supplier's paper, pays,
// writes off the rounding, gives a discount and cancels, as a real delivery goes; the database's totals answer. Each run
// makes its own supplier and stock product; at the end the owner undoes the money, takes the untouched batches off and
// removes them. Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { boughtProduct } from "./bought-product.int.ts";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseSuppliers } from "./suppliers.ts";
import { supabaseInventory } from "./inventory.ts";
import { supabaseMenu } from "./menu.ts";
import { supabaseSettings } from "./settings.ts";
import { supabaseExpenses } from "./expenses.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { invoiceLeft, type SuppliersDb } from "../suppliers.ts";
import type { InventoryDb } from "../inventory.ts";
import type { MenuDb } from "../menu.ts";
import type { SettingsDb } from "../settings.ts";
import type { ExpensesDb } from "../expenses.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now(), supplierName = `Olive House ${stamp}`;
let dev: DevServer, owner: SuppliersDb, waiter: SuppliersDb, adam: SuppliersDb, stock: InventoryDb, menu: MenuDb, settings: SettingsDb, cash: ExpensesDb;
let base = 0, section = 0, oil = 0, supplier = 0, invoice = 0;

/** What the owner does with a test supplier at the end: cancels the money still counted, takes the discount off, removes
 *  the batches nothing was taken from, writes off what the others still cost, then removes the supplier. */
async function clearSupplier(id: number) {
  for (const inv of (await owner.invoicePage({ idSupplier: id, filter: "all", sort: "date", descending: true, offset: 0 })).rows) {
    const d = await owner.invoice(inv.id);
    for (const m of d.money.filter((x) => !x.isReversal && !x.cancelled)) await owner.cancelMoney(newRequestKey(), m.id, "test day ends");
    if (d.discount) await owner.removeDiscount(newRequestKey(), inv.id);
    // a line something ever left cannot be deleted (BATCH_HAS_MOVEMENTS): what is left of it goes out, so its product can be
    // removed, and what it still costs is written off, so nothing is owed
    for (const b of d.batches) {
      if (!b.used) await stock.removeBatch(b.id);
      else if (b.left > 0) await stock.loss(newRequestKey(), "write_off", b.id, b.left, "test day ends");
    }
    const left = invoiceLeft((await owner.invoice(inv.id)).invoice);
    if (left > 0) await owner.pay(newRequestKey(), inv.id, "write_off", left, d.invoice.currency.id, null, "test day ends");
  }
  const s = await owner.supplier(id);
  await owner.updateSupplier(s, { name: s.name, email: s.email, isActive: s.isActive, removed: true });
}
async function clearSection(idMenu: number) {
  const d = await menu.load();
  for (const p of d.products.filter((x) => x.idMenu === idMenu)) await menu.removeProduct(p);
  await menu.removeSection(d.sections.find((s) => s.id === idMenu)!);
}

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const o = await dev.owner(1);
  owner = supabaseSuppliers(o, () => {});
  stock = supabaseInventory(o, () => {});
  menu = supabaseMenu(o, () => {});
  settings = supabaseSettings(o, () => {});
  cash = supabaseExpenses(o, () => {});
  waiter = supabaseSuppliers(await dev.waiter("riva"), () => {});
  adam = supabaseSuppliers(await dev.owner(2), () => {});
  // a run that stopped halfway left its supplier and its section
  for (const s of (await owner.page({ search: "Olive House ", sort: "name", descending: false, offset: 0 })).rows.filter((x) => /^Olive House \d+$/.test(x.name))) await clearSupplier(s.id);
  for (const s of (await menu.load()).sections.filter((x) => /^Supply test \d+$/.test(x.name.en ?? ""))) await clearSection(s.id);
  base = (await owner.currencies()).base.id;
  section = await menu.addSection(newRequestKey(), { en: `Supply test ${stamp}` });
  oil = (await boughtProduct(o, section, { en: `Olive oil ${stamp}` }, "l")).id;   // bought: on a paper, none left yet (0357)
});
after(async () => {
  if (skip) return;
  try {
    if (supplier) await clearSupplier(supplier);
    if (section) await clearSection(section);
  } finally { await dev.close(); }
});

test("a supplier: a name 1 to 200 characters, added once per key, the owner's; Adam never sees it", { skip }, async () => {
  assert.equal(await code(owner.addSupplier(newRequestKey(), "  ", null)), "INVALID_VALUE");
  assert.equal(await code(waiter.addSupplier(newRequestKey(), supplierName, null)), "NO_PERMISSION");
  const key = newRequestKey();
  supplier = await owner.addSupplier(key, supplierName, "orders@olive.example");
  assert.equal(await owner.addSupplier(key, supplierName, "orders@olive.example"), supplier, "a Try again saves nothing twice");
  const s = await owner.supplier(supplier);
  assert.deepEqual([s.email, s.isActive, s.due], ["orders@olive.example", true, 0]);
  assert.equal((await adam.page({ search: supplierName, sort: "name", descending: false, offset: 0 })).rows.some((x) => x.id === supplier), false);
});

test("an invoice grows with each batch received from the paper; kitchen dishes and bad amounts are refused", { skip }, async () => {
  const firstLine = [{ product: { id: oil }, quantity: 10, total: 15000, expiry: "2027-06-30", barcode: null }];
  assert.equal(await code(owner.addInvoiceWithStock(newRequestKey(), 999999999, base, null, firstLine)), "NOT_FOUND");
  const key = newRequestKey();
  invoice = await owner.addInvoiceWithStock(key, supplier, base, null, firstLine);
  assert.equal(await owner.addInvoiceWithStock(key, supplier, base, null, firstLine), invoice);   // a Try again
  const dish = (await menu.load()).products.find((p) => p.isPrepared)!;
  assert.equal(await code(owner.receiveLines(newRequestKey(), invoice, [{ product: { id: dish.id }, quantity: 1, total: 100, expiry: null, barcode: null }])), "PRODUCT_IS_PREPARED");
  assert.equal(await code(owner.receiveLines(newRequestKey(), invoice, [{ product: { id: oil }, quantity: 0, total: 100, expiry: null, barcode: null }])), "NEGATIVE_VALUE");
  assert.ok((await owner.stockProducts()).some((p) => p.id === oil));
  const d = await owner.invoice(invoice);
  assert.deepEqual([d.invoice.total, d.invoice.finalTotal, d.invoice.paid, d.invoice.isPaid], [15000, 15000, 0, false]);
  assert.deepEqual(d.batches.map((b) => [b.idProduct, b.quantity, b.totalCost, b.expiry]), [[oil, 10, 15000, "2027-06-30"]]);
  // the Inventory page shows the batch with its invoice number and supplier
  const b = (await stock.product(oil)).batches[0];
  assert.deepEqual([b.idInvoice, b.invoiceNumber, b.supplier, b.left, b.costBase], [invoice, d.invoice.number, supplierName, 10, 1500]);
  assert.equal((await owner.supplier(supplier)).due, 15000);
});

test("a whole paper in one go: a known product with its expiry and barcode, and a new one; all or nothing (0323)", { skip }, async () => {
  const lines = [
    { product: { id: oil }, quantity: 4, total: 6000, expiry: "2027-01-31", barcode: `OLV${stamp}` },
    { product: { name: { en: `Saffron ${stamp}` }, idMenu: section, unit: "kg" as const }, quantity: 5, total: 25000, expiry: null, barcode: null },
  ];
  // a refused last line saves nothing: no invoice, no new product, no barcode
  // its own supplier, so the later tests' totals stay as they expect; removed at the end (or by the next run's start)
  const paperSupplier = await owner.addSupplier(newRequestKey(), `Olive House ${stamp + 1}`, null);
  const dish = (await menu.load()).products.find((p) => p.isPrepared)!;
  const before = (await owner.invoicePage({ idSupplier: paperSupplier, filter: "all", sort: "date", descending: true, offset: 0 })).total;
  assert.equal(await code(owner.addInvoiceWithStock(newRequestKey(), paperSupplier, base, null, [...lines, { product: { id: dish.id }, quantity: 1, total: 1, expiry: null, barcode: null }])),
    "PRODUCT_IS_PREPARED");
  assert.equal((await owner.invoicePage({ idSupplier: paperSupplier, filter: "all", sort: "date", descending: true, offset: 0 })).total, before, "no invoice");
  assert.equal((await owner.stockProducts()).some((p) => p.name.en === `Saffron ${stamp}`), false, "no new product");
  assert.equal(await code(waiter.addInvoiceWithStock(newRequestKey(), paperSupplier, base, null, lines)), "NO_PERMISSION");
  const key = newRequestKey();
  const paper = await owner.addInvoiceWithStock(key, paperSupplier, base, "2027-01-15", lines);
  assert.equal(await owner.addInvoiceWithStock(key, paperSupplier, base, "2027-01-15", lines), paper, "a Try again saves nothing twice");
  const d = await owner.invoice(paper);
  assert.deepEqual([d.invoice.total, d.invoice.dueDate], [31000, "2027-01-15"]);
  assert.deepEqual(d.batches.map((b) => [b.quantity, b.left, b.totalCost, b.expiry, b.barcode]),
    [[4, 4, 6000, "2027-01-31", `OLV${stamp}`], [5, 5, 25000, null, null]]);
  const products = await owner.stockProducts();
  assert.equal(products.find((p) => p.id === oil)?.barcode, `OLV${stamp}`, "the scan finds the oil next time");
  assert.equal(products.filter((p) => p.name.en === `Saffron ${stamp}`).length, 1, "one new product");
  // the same code on the new saffron: refused, the oil has it
  const saffron = products.find((p) => p.name.en === `Saffron ${stamp}`)!.id;
  assert.equal(await code(owner.receiveLines(newRequestKey(), paper, [{ product: { id: saffron }, quantity: 1, total: 1, expiry: null, barcode: `OLV${stamp}` }])),
    "BARCODE_TAKEN");
  await owner.receiveLines(newRequestKey(), paper, [{ product: { id: saffron }, quantity: 1, total: 5000, expiry: null, barcode: null }]);
  assert.equal((await owner.invoice(paper)).invoice.total, 36000, "one more line on the paper");
  await clearSupplier(paperSupplier);
});

test("an invoice's line: returned, its return cancelled, corrected; never deleted once anything left it (owner, 2026-12-19)", { skip }, async () => {
  // its own supplier, so the other tests' totals and counts stay theirs
  const lineSupplier = await owner.addSupplier(newRequestKey(), `Olive House ${stamp + 2}`, null);
  try {
    const inv = await owner.addInvoiceWithStock(newRequestKey(), lineSupplier, base, null, [
      { product: { id: oil }, quantity: 10, total: 15000, expiry: null, barcode: null },
      { product: { id: oil }, quantity: 2, total: 3000, expiry: null, barcode: null },
    ]);
    const line = async () => (await owner.invoice(inv)).batches;
    let [bottles, spare] = await line();
    assert.deepEqual([bottles.used, bottles.returns, spare.used], [false, [], false], "nothing left them yet: both may be deleted");

    // 3 l leaked and went back: the invoice goes down by what they cost (3 × 1,500); a Try again saves nothing twice
    const key = newRequestKey();
    await stock.loss(key, "returned_to_supplier", bottles.id, 3, "leaking");
    await stock.loss(key, "returned_to_supplier", bottles.id, 3, "leaking");
    let d = await owner.invoice(inv);
    [bottles, spare] = d.batches;
    assert.equal(d.invoice.total, 13500);
    assert.deepEqual([bottles.left, bottles.used, bottles.returns.map((r) => [r.quantity, r.note, r.cancelled])], [7, true, [[3, "leaking", false]]]);
    assert.equal(spare.used, false, "another line's return does not mark it");
    assert.equal(await code(stock.removeBatch(bottles.id)), "BATCH_HAS_MOVEMENTS");

    // the return was a mistake: cancelled, the 3 l come back, the invoice too; the line is still used, so still not deleted
    await stock.cancelMovement(newRequestKey(), bottles.returns[0].id, "it was the other bottle");
    d = await owner.invoice(inv);
    [bottles] = d.batches;
    assert.equal(d.invoice.total, 18000);
    assert.deepEqual([bottles.left, bottles.quantity, bottles.used, bottles.returns.map((r) => r.cancelled)], [10, 10, true, [true]],
      "full again, but something left it once (read from its movements, not from left)");
    assert.equal(await code(stock.removeBatch(bottles.id)), "BATCH_HAS_MOVEMENTS");

    // the paper said 8 l for 12,000: corrected; the untouched line is deleted
    await stock.correct(bottles.id, 8, 12000, "paper said 8");
    await stock.removeBatch(spare.id);
    d = await owner.invoice(inv);
    assert.deepEqual([d.invoice.total, d.batches.map((b) => [b.quantity, b.left, b.totalCost])], [12000, [[8, 8, 12000]]]);

    // paid in full: a return would leave it overpaid, so it is refused and nothing is saved (INVOICE PAID ABOVE TOTAL RULE)
    await owner.pay(newRequestKey(), inv, "payment", 12000, base, "transfer", null);
    assert.equal(await code(stock.loss(newRequestKey(), "returned_to_supplier", bottles.id, 1, null)), "OVERPAY");
    d = await owner.invoice(inv);
    assert.deepEqual([d.invoice.total, d.batches[0].left, d.batches[0].returns.length], [12000, 8, 1]);
  } finally { await clearSupplier(lineSupplier); }
});

test("money: never above the invoice, never a refund above what was paid; a write-off settles it; a cancel counts once", { skip }, async () => {
  assert.equal(await code(owner.pay(newRequestKey(), invoice, "payment", 15001, base, "transfer", null)), "OVERPAY");
  assert.equal(await code(owner.pay(newRequestKey(), invoice, "payment", 1000, base, null, null)), "INVALID_VALUE", "money needs a method");
  assert.equal(await code(owner.pay(newRequestKey(), invoice, "refund", 1, base, "transfer", null)), "REFUND_TOO_BIG");
  const key = newRequestKey();
  await owner.pay(key, invoice, "payment", 14800, base, "transfer", null);
  await owner.pay(key, invoice, "payment", 14800, base, "transfer", null);
  assert.equal(invoiceLeft((await owner.invoice(invoice)).invoice), 200);
  await owner.pay(newRequestKey(), invoice, "write_off", 200, base, "cash", "rounding");
  const d = await owner.invoice(invoice);
  assert.equal(d.invoice.isPaid, true);
  assert.deepEqual(d.money.map((m) => [m.type, m.method, m.amount]), [["payment", "transfer", 14800], ["write_off", null, 200]]);
  assert.equal((await owner.supplier(supplier)).due, 0);
  const cancelKey = newRequestKey();
  await owner.cancelMoney(cancelKey, d.money[0].id, "typed twice");
  // "Try again" with the same key after a lost reply: the first result, never "Already cancelled", nothing saved again (0248)
  await owner.cancelMoney(cancelKey, d.money[0].id, "typed twice");
  assert.equal((await owner.invoice(invoice)).money.filter((m) => m.isReversal).length, 1, "one cancellation row");
  assert.equal(await code(owner.cancelMoney(newRequestKey(), d.money[0].id, "")), "ALREADY_CANCELLED");
  const after = await owner.invoice(invoice);
  assert.deepEqual([after.invoice.paid, after.invoice.isPaid], [200, false]);
  assert.equal(await code(owner.cancelMoney(newRequestKey(), after.money.find((m) => m.isReversal)!.id, "")), "ALREADY_A_REVERSAL");
});

test("a discount: never leaving the invoice overpaid (a percent may have decimals), taken off again", { skip }, async () => {
  await owner.pay(newRequestKey(), invoice, "payment", 14800, base, "transfer", null);
  assert.equal(await code(owner.setDiscount(invoice, { type: "percent", value: 10 })), "OVERPAY");
  assert.equal(await code(owner.setDiscount(invoice, { type: "percent", value: 12.5 })), "OVERPAY", "12.5% is read as 12.5%: 13,125 is below the 14,800 paid");
  assert.equal((await owner.invoice(invoice)).discount, null, "a refused discount saves nothing");
  await owner.cancelMoney(newRequestKey(), (await owner.invoice(invoice)).money.filter((m) => !m.cancelled && m.type === "payment").at(-1)!.id, "paid after the discount");
  await owner.setDiscount(invoice, { type: "amount", value: 1000 });
  const d = await owner.invoice(invoice);
  assert.deepEqual([d.discount, d.invoice.finalTotal], [{ type: "amount", value: 1000 }, 14000]);
  const offKey = newRequestKey();
  await owner.removeDiscount(offKey, invoice);
  await owner.removeDiscount(offKey, invoice);   // "Try again" with the same key: the first result, never "no discount" (0251)
  assert.equal((await owner.invoice(invoice)).invoice.finalTotal, 15000);
});

test("the table: searched, sorted and counted by the database; what is owed only for a login with a money permission", { skip }, async () => {
  const mine = await owner.page({ search: String(stamp), sort: "name", descending: false, offset: 0 });
  assert.deepEqual([mine.total, mine.rows[0]?.id, mine.rows[0]?.invoices, mine.rows[0]?.due], [1, supplier, 1, 14800]);
  const all = await owner.page({ search: "", sort: "due", descending: true, offset: 0 });
  assert.ok(all.rows.every((r, i, a) => i === 0 || a[i - 1].due >= r.due));
  assert.equal(all.rows.length, Math.min(50, all.total));
  assert.equal(await code(waiter.page({ search: "", sort: "due", descending: true, offset: 0 })), "NO_PERMISSION");
});

// a currency turned off later (0250 lets it go only once nothing is left in it): its old rows still show in it, never in the
// base. Example: Riva paid Abu Ali $1,000, then stopped taking dollars; his invoice showed 1,000 IQD. XTS is the ISO code for
// tests, so Riva's own dollars are never turned off; it is left off at the end, as a real owner leaves it.
test("money in a currency turned off later still shows in that currency; only the ones still on are offered", { skip }, async () => {
  const allCur = async () => (await settings.page({ sort: "code", descending: false, offset: 0 })).rows;
  const turn = async (isActive: boolean) => {
    const c = (await allCur()).find((x) => x.code === "XTS")!;
    if (c.isActive !== isActive) await settings.updateCurrency(c, { code: c.code, symbol: c.symbol, isActive });
    return c.id;
  };
  if (!(await allCur()).some((x) => x.code === "XTS")) await settings.addCurrency("XTS", "¤");
  const xts = await turn(true);
  await settings.setRate(xts, 1000, "base_per_unit");
  const other = await owner.addSupplier(newRequestKey(), `Olive House ${stamp + 1}`, null);
  try {
    const inv = await owner.addInvoiceWithStock(newRequestKey(), other, xts, null, [{ product: { id: oil }, quantity: 1, total: 10, expiry: null, barcode: null }]);
    await owner.pay(newRequestKey(), inv, "payment", 10, xts, "transfer", null);
    await cash.moveCash(newRequestKey(), 5, xts, false, `xts float ${stamp}`);
    await cash.moveCash(newRequestKey(), -5, xts, false, `xts float back ${stamp}`);
    await turn(false);

    const d = await owner.invoice(inv);
    assert.equal(d.invoice.currency.code, "XTS", "the invoice in its own currency, not the base");
    assert.deepEqual(d.money.map((m) => m.currency.code), ["XTS"]);
    assert.equal((await owner.invoicePage({ idSupplier: other, filter: "all", sort: "date", descending: true, offset: 0 })).rows[0].currency.code, "XTS");
    assert.equal((await stock.product(oil)).batches.find((b) => b.idInvoice === inv)!.currency.code, "XTS", "the batch's cost too");
    const e = await cash.load();
    assert.deepEqual(e.moves.filter((m) => m.note?.endsWith(String(stamp))).map((m) => m.currency.code), ["XTS", "XTS"]);
    assert.equal(e.drawer.some((x) => x.currency.id === xts), false, "no drawer card for a currency turned off (it holds nothing)");
    assert.equal(e.drawer.filter((x) => x.currency.isBase).length, 1, "and no second base card in its place");
    for (const offered of [(await owner.currencies()).currencies, e.currencies]) assert.equal(offered.some((c) => c.id === xts), false);
  } finally {
    await turn(true);   // cancelling its money takes an offered currency
    await clearSupplier(other);
    await turn(false);
  }
});
