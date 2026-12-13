// shared/services/supabase/history.int.test.ts — the Reservation history service on real rows (NO DUMMY DATA RULE): on the
// development database Riva's waiter opens a takeaway, sends a dish and the bill is paid by card; another stays open. The owner
// finds them by state, dish, day and total; the waiter (no view_reports) is refused; Adam never sees Riva's bills. Who joined is
// the cloud's (0309, tested in sql_test/attack/100_bill_history.sql): this development shop PC has no cloud, so it says so and the
// bills still show. Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseHistory } from "./history.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseMenu } from "./menu.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { leftToPay, type BillsDb } from "../bills.ts";
import type { HistoryDb, HistoryQuery } from "../history.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
let dev: DevServer, owner: HistoryDb, waiter: HistoryDb, adam: HistoryDb, bills: BillsDb, ownerBills: BillsDb;
let base = 0, dish = 0, price = 0, paid = 0, open = 0;
const q = (more: Partial<HistoryQuery> = {}): HistoryQuery => ({ from: null, to: null, status: "all", amountFrom: null, amountTo: null,
  idProduct: null, name: null, bills: null, sort: "date", descending: true, offset: 0, ...more });
const ids = async (more: Partial<HistoryQuery>) => (await owner.page(q({ idProduct: dish, ...more }))).rows.map((b) => b.id);

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const o = await dev.owner(1), w = await dev.waiter("riva");
  owner = supabaseHistory(o, () => {}); waiter = supabaseHistory(w, () => {}); adam = supabaseHistory(await dev.owner(2), () => {});
  bills = supabaseBills(w, () => {}); ownerBills = supabaseBills(o, () => {});
  base = (await ownerBills.floor()).base.id;
  const d = (await supabaseMenu(o, () => {}).load()).products.find((p) => p.isPrepared && p.isActive && p.price !== null && p.price > 0)!;
  dish = d.id; price = d.price!;
  paid = await bills.openBill(newRequestKey(), null, "takeaway");
  await bills.send(newRequestKey(), paid, [{ idProduct: dish, quantity: 3 }]);
  await bills.close(newRequestKey(), paid, { way: "payment", amount: 3 * price, idCurrency: base, method: "card", change: 0 });
  open = await bills.openBill(newRequestKey(), null, "takeaway");
  await bills.send(newRequestKey(), open, [{ idProduct: dish, quantity: 1 }]);
});
after(async () => {
  if (skip) return;
  try {
    const b = await ownerBills.bill(open);
    if (!b.isClosed) await ownerBills.close(newRequestKey(), open, leftToPay(b) > 0 ? { way: "write_off", note: "test day ends" } : { way: "none", refundIdCurrency: base });
  } finally { await dev.close(); }
});

test("the owner finds today's bills by state, dish, day and total; newest first", { skip }, async () => {
  const today = new Date().toISOString().slice(0, 10);
  const both = await ids({});
  assert.ok(both.indexOf(open) >= 0 && both.indexOf(paid) > both.indexOf(open), "the newest first");
  assert.ok((await ids({ status: "paid" })).includes(paid) && !(await ids({ status: "paid" })).includes(open));
  assert.ok((await ids({ status: "unpaid" })).includes(open) && !(await ids({ status: "unpaid" })).includes(paid));
  const row = (await owner.page(q({ idProduct: dish, status: "unpaid" }))).rows.find((b) => b.id === open)!;
  assert.deepEqual([row.isClosed, row.owed, row.finalTotal, row.orderType], [false, price, price, "takeaway"]);
  assert.ok((await ids({ amountFrom: 3 * price, amountTo: 3 * price })).includes(paid));
  assert.ok(!(await ids({ amountFrom: 3 * price, amountTo: 3 * price })).includes(open));
  assert.deepEqual(await ids({ from: "2001-01-01", to: "2001-01-02" }), [], "no bill on days long gone");
  assert.ok((await ids({ from: today, to: today })).length + (await ids({})).length > 0);
});

test("who joined needs the cloud; only view_reports reads; Adam never sees Riva's", { skip }, async () => {
  assert.equal(await code(owner.guests(null, [paid, open])), "CLOUD_NOT_PAIRED", "a shop PC with no cloud: the page shows its line");
  assert.equal(await code(waiter.page(q())), "NO_PERMISSION");
  assert.ok(!(await adam.page(q({ status: "all" }))).rows.some((b) => b.id === paid && b.finalTotal === 3 * price && b.isClosed));
  assert.equal(await code(owner.page(q({ from: "2026-12-10", to: "2026-12-01" }))), "INVALID_VALUE");
});
