// shared/services/supabase/inventory.int.test.ts — the Inventory service on real rows (NO DUMMY DATA RULE): Riva's owner adds
// a product kept in stock on the development copy of the cloud database, buys a batch of it on a supplier's paper (the only
// way stock comes in: STOCK FROM AN INVOICE RULE, 0371), records a loss and cancels it, the waiter sells some on a takeaway,
// and the owner corrects the batch, as a real day goes; the database's stock answers. Each run makes its own section and
// product, and at the end the owner writes off what is left, removes them and writes off what the papers still owe. The last test records a loss on the development shop PC too, where every call reaches the database as the staff
// login (shop-pc/server/README.md). Skipped without the development databases.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { boughtMore, boughtProduct } from "./bought-product.int.ts";
import { startDevServer, devSkip } from "./dev-server.int.ts";
import { supabaseInventory } from "./inventory.ts";
import { supabaseMenu } from "./menu.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseSuppliers } from "./suppliers.ts";
import { invoiceLeft } from "../suppliers.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import type { InventoryDb, StockQuery } from "../inventory.ts";
import type { MenuDb } from "../menu.ts";
import type { SupabaseClient } from "@supabase/supabase-js";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now(), name = `Rice ${stamp}`;
let dev: DevCloud, client: SupabaseClient, owner: InventoryDb, waiter: InventoryDb, adam: InventoryDb, menu: MenuDb;
let section = 0, rice = 0, batch = 0;
const papers: number[] = [];   // the papers this run bought on, settled at the end
/** More rice bought on a new paper, as the Supplier page does. Returns the batch. */
const buy = async (quantity: number, total: number, expiry: string | null = null) => {
  const got = await boughtMore(client, rice, quantity, total, expiry);
  papers.push(got.invoice);
  return got.batch;
};
const q = (search: string, more: Partial<StockQuery> = {}): StockQuery =>
  ({ filter: "all", search, sort: "name", descending: false, language: "en", offset: 0, ...more });
const left = async () => (await owner.product(rice)).batches.find((b) => b.id === batch)!.left;

/** What the owner does with a test section at the end: writes off every unit still in stock, then removes the products
 *  and the section (a removed product keeps its batches, the way the history needs them). */
async function clear(idMenu: number) {
  const d = await menu.load();
  for (const p of d.products.filter((x) => x.idMenu === idMenu)) {
    for (const b of (await owner.product(p.id)).batches.filter((x) => x.left > 0))
      await owner.loss(newRequestKey(), "write_off", b.id, b.left, "test day ends");
    await menu.removeProduct(p);
  }
  await menu.removeSection(d.sections.find((s) => s.id === idMenu)!);
}

before(async () => {
  if (skip) return;
  dev = await startDevCloud();
  const o = client = await dev.owner(1);
  owner = supabaseInventory(o, () => {});
  menu = supabaseMenu(o, () => {});
  waiter = supabaseInventory(await dev.waiter("riva"), () => {});
  adam = supabaseInventory(await dev.owner(2), () => {});
  // a run that stopped halfway left its section
  for (const s of (await menu.load()).sections.filter((x) => /^Stock test \d+$/.test(x.name.en ?? ""))) await clear(s.id);
  section = await menu.addSection(newRequestKey(), { en: `Stock test ${stamp}` });
  rice = (await boughtProduct(o, section, { en: name }, "kg")).id;   // bought: on a paper, none left yet (0357)
  await menu.setPrice(rice, 1500);
});
after(async () => {
  if (skip) return;
  try {
    if (section) await clear(section);
    // what a paper still owes is written off, so the test supplier owes nothing after the run
    const suppliers = supabaseSuppliers(client, () => {});
    for (const id of papers) {
      const d = (await suppliers.invoice(id)).invoice;
      if (invoiceLeft(d) > 0) await suppliers.pay(newRequestKey(), id, "write_off", invoiceLeft(d), d.currency.id, null, "test day ends");
    }
  } finally { await dev.close(); }
});

test("a batch bought on a paper shows in the table with its cost and its paper", { skip }, async () => {
  batch = await buy(20, 30000, "2027-01-31");
  const { batches } = await owner.product(rice);
  assert.equal(batches.length, 1);
  assert.equal(batches[0].id, batch);
  assert.deepEqual([batches[0].quantity, batches[0].left, batches[0].totalCost, batches[0].costBase, batches[0].supplier],
    [20, 20, 30000, 1500, "Paper test supplier"]);
  assert.ok(batches[0].idInvoice !== null && batches[0].invoiceNumber !== null, "the paper and its number, for the line under Stock out");
  const page = await owner.list(q(name));
  assert.equal(page.total, 1);
  assert.deepEqual([page.rows[0].left, page.rows[0].batches, page.rows[0].expiry, page.rows[0].costEach, page.rows[0].value, page.rows[0].share],
    [20, 1, "2027-01-31", 1500, 30000, 1]);
  assert.equal((await adam.list(q(name))).total, 0, "Adam never sees it");
});

test("a loss takes units from the batch staff chose, never more than it holds, once per key; a cancel brings them back once", { skip }, async () => {
  const key = newRequestKey();
  await owner.loss(key, "damaged", batch, 1.5, " Bag torn ");
  await owner.loss(key, "damaged", batch, 1.5, " Bag torn ");
  assert.equal(await left(), 18.5);
  assert.equal(await code(owner.loss(newRequestKey(), "write_off", batch, 100, null)), "INSUFFICIENT_STOCK");
  assert.equal(await code(owner.loss(newRequestKey(), "consumed", batch, 0, null)), "NEGATIVE_VALUE");
  const m = (await owner.product(rice)).movements.find((x) => x.type === "damaged")!;
  assert.deepEqual([m.quantity, m.note, m.cancelled], [1.5, "Bag torn", false]);
  const cancelKey = newRequestKey();
  await owner.cancelMovement(cancelKey, m.id, "found the bag");
  assert.equal(await left(), 20);
  // "Try again" with the same key after a lost reply: the first result, never "Already cancelled", nothing saved again (0248)
  await owner.cancelMovement(cancelKey, m.id, "found the bag");
  assert.equal(await left(), 20, "the bag is back once");
  assert.equal(await code(owner.cancelMovement(newRequestKey(), m.id, "")), "ALREADY_CANCELLED");
  const moves = (await owner.product(rice)).movements;
  assert.equal(moves.find((x) => x.id === m.id)!.cancelled, true);
  // the row that cancels it is never listed (list_stock_outs), and it cannot be cancelled itself
  const reversal = Number((await dev.admin.query("SELECT id FROM public.product_finish_movement WHERE id_business = 1 AND id_reversed_movement = $1",
    [m.id])).rows[0].id);
  assert.equal(moves.some((x) => x.id === reversal), false, "the row that cancels a stock out is not listed");
  assert.equal(await code(owner.cancelMovement(newRequestKey(), reversal, "")), "ALREADY_A_REVERSAL");
});

test("a sale takes stock and is cancelled only on its bill; a correction never goes below what left; only an untouched batch is deleted", { skip }, async () => {
  const bills = supabaseBills(await dev.waiter("riva"), () => {});
  const base = (await bills.floor()).base.id;
  const bill = await bills.openBill(newRequestKey(), null, "takeaway");
  await bills.send(newRequestKey(), bill, [{ idProduct: rice, quantity: 2 }]);
  await bills.close(newRequestKey(), bill, { way: "payment", amount: 3000, idCurrency: base, method: "cash", change: 0 });
  assert.equal(await left(), 18);
  assert.equal((await owner.product(rice)).movements.some((m) => m.type === "sold"), false, "sales are left out of the losses");
  const sale = (await dev.admin.query("SELECT id FROM public.product_finish_movement WHERE id_business = 1 AND id_product_finish = $1 AND type = 'sold'", [batch])).rows[0].id;
  assert.equal(await code(owner.cancelMovement(newRequestKey(), Number(sale), "")), "MOVEMENT_LINKED");

  assert.equal(await code(owner.correct(batch, 1, 1500, null)), "BATCH_TOO_SMALL", "2 already sold");
  await owner.correct(batch, 25, 37500, "five more on the paper");
  assert.equal(await left(), 23);
  assert.equal((await owner.product(rice)).batches.find((b) => b.id === batch)!.expiry, "2027-01-31", "omitting expiry keeps existing date");
  await owner.correct(batch, 25, 37500, "fixed expiry year", "2027-06-30");
  assert.equal((await owner.product(rice)).batches.find((b) => b.id === batch)!.expiry, "2027-06-30", "correct updates expiry even after sales");
  assert.equal(await code(owner.correct(batch, 25, 37500, "bad year", "1999-12-31")), "EXPIRY_INVALID");
  await owner.correct(batch, 25, 37500, "no expiry on box", null);
  assert.equal((await owner.product(rice)).batches.find((b) => b.id === batch)!.expiry, null, "null expiry clears it");
  await owner.correct(batch, 25, 37500, "restore expiry", "2027-01-31");
  assert.equal(await code(owner.removeBatch(batch)), "BATCH_HAS_MOVEMENTS");
  const fresh = await buy(5, 7500);
  await owner.removeBatch(fresh);
  assert.deepEqual((await owner.product(rice)).batches.map((b) => b.id), [batch]);
  assert.equal(await code(owner.removeBatch(fresh)), "NOT_FOUND", "a second tap on Delete");
});

test("the table: sorted, filtered and counted by the database; costs only for a login that may see them", { skip }, async () => {
  const all = await owner.list(q("", { sort: "value", descending: true }));
  assert.equal(all.counts.all, all.counts.in + all.counts.out);
  const values = all.rows.map((r) => r.value);
  const nums = values.filter((v): v is number => v !== null);
  assert.ok(nums.every((v, i) => i === 0 || nums[i - 1] >= v), "dearest first");
  assert.ok(values.indexOf(null) === -1 || values.slice(values.indexOf(null)).every((v) => v === null), "empty values last");
  assert.equal(all.rows.length, Math.min(50, all.total));
  assert.equal((await owner.list(q(name, { filter: "out" }))).total, 0);
  assert.equal((await owner.list(q(name, { filter: "in" }))).total, 1);
  const w = await waiter.list(q(name));
  assert.equal(w.costsSeen, false);
  assert.deepEqual([w.rows[0].costEach, w.rows[0].value, w.value], [null, null, null]);
  assert.equal(await code(waiter.list(q(name, { sort: "cost" }))), "NO_PERMISSION");
});

test("a product's batches (live soonest-expiry first, then empty newest first) and stock outs come 50 at a time, each once, with counts", { skip }, async () => {
  // a cook records 55 small bags used, one at a time, as a real kitchen does over weeks (2026-12-11: all at once, 3,000 never came)
  for (let i = 0; i < 55; i++) await owner.loss(newRequestKey(), "consumed", batch, 0.1, null);
  const noExpiry = await buy(2, 3000, null);
  const expired = await buy(1, 1500, "2020-01-01");
  const first = await owner.product(rice);
  assert.equal(first.movements.length, 50, "50 at first");
  assert.equal(first.movementTotal, 56, "the 55 bags and the damaged bag, counted by the database");
  assert.ok(first.movements.every((m, i) => i === 0 || first.movements[i - 1].createdAt >= m.createdAt), "stock outs newest first");
  assert.deepEqual(first.batches.map((b) => b.id), [expired, batch, noExpiry], "live batches ordered expired/soonest expiry first, no-expiry last");
  const all = await owner.product(rice, { batches: 50, outs: 100 });
  assert.equal(new Set(all.movements.map((m) => m.id)).size, 56, "50 more: every one, each once");
  assert.equal(all.movements.filter((m) => m.cancelled).length, 1, "the damaged bag still says cancelled");
  const one = await owner.product(rice, { batches: 1, outs: 50 });
  assert.deepEqual([one.batches.length, one.batchTotal, one.batches[0].id], [1, 3, expired], "page of 1 returns the expired live batch first, with all 3 counted");
  // writing off the expired batch moves it behind all remaining live batches
  await owner.loss(newRequestKey(), "write_off", expired, 1, "expired");
  assert.deepEqual((await owner.product(rice)).batches.map((b) => b.id), [batch, noExpiry, expired], "depleted batches move below live batches");
});

test("on a shop PC the owner records a loss too", { skip: devSkip }, async () => {
  const pc = await startDevServer();
  try {
    const o = supabaseInventory(await pc.owner(1), () => {});
    const any = (await o.list(q("", { filter: "in" }))).rows[0];
    const b = (await o.product(any.id)).batches.find((x) => x.left > 0)!;
    const k = newRequestKey();
    assert.equal(await code(o.loss(k, "damaged", b.id, Math.min(1, b.left), "test")), "OK");
    const m = (await o.product(any.id)).movements.find((x) => x.type === "damaged" && !x.cancelled);
    if (m) await o.cancelMovement(newRequestKey(), m.id, "test");
  } finally { await pc.close(); }
});
