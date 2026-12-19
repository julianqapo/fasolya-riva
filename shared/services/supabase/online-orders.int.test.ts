// shared/services/supabase/online-orders.int.test.ts — the Online orders service on real rows (NO DUMMY DATA RULE): on the
// development copy of the cloud database a customer signs up in the customer app with an email code and orders takeaways
// from Riva, and Riva's owner approves, rejects and follows them on the Online orders page, as a real evening goes; the
// database's rules answer (SHOWN PRICE RULE, a second tablet's approval, a line rejected without a reason). Every bill a
// run makes it closes. Skipped without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseOnlineOrders } from "./online-orders.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseMenu } from "./menu.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { leftToPay, type BillsDb } from "../bills.ts";
import { nextStep, type OnlineOrdersDb } from "../online-orders.ts";
import type { CustomerServices } from "../customer.ts";
import type { MenuDb } from "../menu.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const RIVA = 1, BURGER = 1001;   // Riva's burger, 15,000 IQD (sql_test/01_two_businesses.sql)
let cloud: DevCloud, staff: OnlineOrdersDb, adam: OnlineOrdersDb, bills: BillsDb, menu: MenuDb, lana: CustomerServices, price = 0;
const opened: number[] = [];
const waiting = async (group: string) => (await staff.listWaiting()).orders.find((o) => o.orderGroup === group);
/** How an approved takeaway ends as staff work it: ready, paid (what is still owed written off by the owner), picked up. */
async function finish(idBill: number) {
  const row = async () => (await staff.approved({ sort: "bill", descending: true, offset: 0 })).rows.find((r) => r.idBill === idBill);
  let o = await row();
  if (o?.step === "preparing") { await staff.setStep(o.id, "done"); o = await row(); }
  const b = await bills.bill(idBill);
  if (!b.isClosed) await bills.close(newRequestKey(), idBill, leftToPay(b) > 0 ? { way: "write_off", note: "test evening ends" } : { way: "none", refundIdCurrency: (await bills.floor()).base.id });
  o = await row();   // closing a ready takeaway marks it picked up by itself
  if (o) await staff.setStep(o.id, nextStep(o));
}
/** A customer signs up in the customer app: their email, the code from their mailbox, their name and nickname. */
async function signUp(name: string, nickname: string) {
  const c = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  const email = `${nickname.toLowerCase()}.${Date.now()}@test.io`;
  await c.auth.sendCode(email, "ar");
  const s = await c.auth.verifyCode(email, cloud.codeFor(email)!);
  assert.equal(s.profile, null, "a new email has no account until the name step");
  await c.auth.register(name, nickname);
  return c;
}
const order = (quantity = 1) => lana.place.checkout(newRequestKey(), RIVA, [{ idProduct: BURGER, quantity }], "takeaway");

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  const o = await cloud.owner(RIVA);
  staff = supabaseOnlineOrders(o, () => {});
  bills = supabaseBills(o, () => {});
  menu = supabaseMenu(o, () => {});
  adam = supabaseOnlineOrders(await cloud.owner(2), () => {});
  // a run that stopped halfway left orders on their way: staff finish them
  for (const r of (await staff.approved({ sort: "bill", descending: false, offset: 0 })).rows) await finish(r.idBill);
  // a run stopped while the price was raised (the PRICE_CHANGED test) left it there: the owner puts the 15,000 back
  if ((await menu.load()).products.find((p) => p.id === BURGER)!.price !== 15000) await menu.setPrice(BURGER, 15000);
  price = (await menu.load()).products.find((p) => p.id === BURGER)!.price!;
  lana = await signUp("Lana Aziz", "Lana");
});
after(async () => {
  if (skip) return;
  try { for (const id of opened) await finish(id); } finally { await cloud.close(); }
});

test("an order waits for staff at the price the customer saw; approving puts it on one bill, once; Adam never sees it", { skip }, async () => {
  const group = await order(2);
  const w = (await waiting(group))!;
  assert.deepEqual([w.orderType, w.customerName, w.table, w.gift], ["takeaway", "Lana", null, null]);
  assert.deepEqual(w.lines.map((l) => [l.quantity, l.priceShown]), [[2, price]]);
  assert.equal(w.expiresAt!.getTime() - w.createdAt.getTime(), 30 * 60_000, "it waits 30 minutes");
  assert.equal((await adam.listWaiting()).orders.some((o) => o.orderGroup === group), false);
  const { idReservation } = await staff.approve(group, []);
  assert.ok(idReservation);
  opened.push(idReservation);
  assert.equal(await code(staff.approve(group, [])), "ORDER_NOT_PENDING", "a second tablet, or Try again");
  assert.equal(await waiting(group), undefined);
  const b = await bills.bill(idReservation);
  assert.deepEqual(b.lines.map((l) => [l.idProduct, l.quantity, l.price]), [[BURGER, 2, price]]);
  assert.ok((await lana.orders.mine()).waiting.every((g) => g.group !== group || g.status === "approved"));
});

test("an approved takeaway moves only to its next step; ready, then picked up, and it leaves the list", { skip }, async () => {
  const id = opened[0];
  const row = () => staff.approved({ sort: "bill", descending: true, offset: 0 }).then((p) => p.rows.find((r) => r.idBill === id));
  const o = (await row())!;
  assert.deepEqual([o.step, o.orderType, o.customer, o.total, o.paid], ["preparing", "takeaway", "Lana", 2 * price, 0], "staff see her nickname");
  assert.equal(await code(staff.setStep(o.id, "picked_up")), "STATUS_ALREADY_CHANGED", "not its next step");
  await staff.setStep(o.id, nextStep(o));
  const ready = (await row())!;
  assert.equal(ready.step, "done");
  await bills.close(newRequestKey(), id, { way: "payment", amount: 2 * price, idCurrency: (await bills.floor()).base.id, method: "card", change: 0 });
  assert.equal(await row(), undefined, "paid and closed, a ready takeaway is picked up: no longer on its way");
  assert.equal(await code(staff.setStep(ready.id, nextStep(ready))), "STATUS_ALREADY_CHANGED", "a second tap on Picked up");
});

// REQUEST KEY RULE (0251): a cancel whose reply was lost, tapped again with its key, shows it cancelled; before, it said
// "Someone else moved this order", read as gone out for delivery. Example: the grill breaks, Riva cancels Lana's burger on
// slow Wi-Fi and taps Try again.
test("cancelling an approved order: Try again with its key gives the first result; another tablet is told it is already cancelled", { skip }, async () => {
  const group = await order();
  const { idReservation } = await staff.approve(group, []);
  const o = (await staff.approved({ sort: "bill", descending: true, offset: 0 })).rows.find((r) => r.idBill === idReservation)!;
  const k = newRequestKey();
  await staff.cancelOrder(k, o.id, "The grill broke", false);
  await staff.cancelOrder(k, o.id, "The grill broke", false);
  assert.equal(await code(staff.cancelOrder(k, o.id, "The grill broke", true)), "REQUEST_KEY_REUSED", "the same key, now wasted: not saved twice");
  assert.equal(await code(staff.cancelOrder(newRequestKey(), o.id, "again", false)), "ALREADY_CANCELLED", "another tablet's tap");
  assert.equal((await bills.bill(idReservation!)).isClosed, true, "its empty bill closed");
});

test("rejecting: each unticked line needs a reason; every line unticked rejects the order and makes no bill", { skip }, async () => {
  const group = await order();
  const line = (await waiting(group))!.lines[0];
  assert.equal(await code(staff.approve(group, [{ id: line.id, reason: " " }])), "NOTE_REQUIRED");
  assert.equal((await staff.approve(group, [{ id: line.id, reason: "Out of bread" }])).idReservation, null);
  const mine = (await lana.orders.mine()).waiting.find((g) => g.group === group)!;
  assert.deepEqual([mine.status, mine.rejectedReason], ["rejected", "Out of bread"]);
});

test("a price changed after the customer ordered is refused; the customer's own cancel stops the approval", { skip }, async () => {
  const group = await order();
  await menu.setPrice(BURGER, price + 1000);
  try {
    assert.equal(await code(staff.approve(group, [])), "PRICE_CHANGED");
  } finally { await menu.setPrice(BURGER, price); }
  const line = (await waiting(group))!.lines[0];
  assert.equal((await staff.approve(group, [{ id: line.id, reason: "The price changed, please order again" }])).idReservation, null);
  const mind = await order();
  await lana.orders.cancel(RIVA, mind);
  assert.equal(await code(staff.approve(mind, [])), "ORDER_NOT_PENDING");
});

test("a gift: a wish waits only once someone at another table gives it; it is billed to the giver's bill", { skip }, async () => {
  // Sara sits at table 5, Lana at table 77; each joins her table's bill with its QR code
  const sara = await signUp("Sara Ali", "Sara");
  const place = (await bills.floor()).places.find((p) => p.number === 77)?.id ?? await bills.addPlace(newRequestKey(), 77, null);
  const atFive = await bills.openBill(newRequestKey(), 1000, "on_site"), atSeventySeven = await bills.openBill(newRequestKey(), place, "on_site");
  opened.push(atFive, atSeventySeven);
  await sara.table.join(RIVA, atFive, (await bills.bill(atFive)).joinToken);
  await lana.table.join(RIVA, atSeventySeven, (await bills.bill(atSeventySeven)).joinToken);
  await sara.table.makeWish(RIVA, BURGER);
  const wish = (await lana.table.wishes(RIVA)).find((w) => w.nickname === "Sara")!;
  assert.deepEqual([wish.idProduct, wish.table], [BURGER, "5"]);
  assert.equal((await staff.listWaiting()).orders.some((o) => o.gift === null && o.customerName === "Sara"), false, "a wish nobody gave does not wait for staff");
  await lana.table.gift(RIVA, wish.id);
  const g = (await staff.listWaiting()).orders.find((o) => o.customerName === "Sara" && o.gift)!;
  assert.deepEqual([g.table, g.idBill, g.expiresAt, g.gift], ["5", atFive, null, { from: "Lana", fromTable: "77", fromBill: atSeventySeven }]);
  const mine = (await sara.orders.mine()).waiting.find((w) => w.group === g.orderGroup)!;
  assert.deepEqual([mine.isGiftWish, mine.gifted, mine.gifterTable], [true, true, "77"], "Sara sees who gave it");
  assert.equal((await staff.approve(g.orderGroup, [])).idReservation, atSeventySeven);
  assert.deepEqual((await bills.bill(atSeventySeven)).lines.map((l) => l.idProduct), [BURGER]);
  assert.equal((await bills.bill(atFive)).lines.length, 0);
});

test("a line id that is not in the order is refused, never ignored", { skip }, async () => {
  const group = await order();
  const answer = await staff.approve(group, [{ id: 999999999, reason: "x" }]).then((r) => r, errorCode);
  if (typeof answer === "object" && answer.idReservation) opened.push(answer.idReservation);
  assert.equal(typeof answer === "string" ? answer : "OK", "INVALID_VALUE");
});
