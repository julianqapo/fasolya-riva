// shop-pc/server/src/cloud/orders.int.test.ts — app orders in hybrid (orders.ts) through the whole server, against the development
// shop PC database (fasolya_dev, scripts/dev-setup.sh: Riva is business 1) and a pretend cloud that keeps the waiting orders
// the way the real one does (set_pending_order_status: each only if still waiting). Runs only when FASOLYA_DEV_DB_URL and
// FASOLYA_DEV_ADMIN_URL are set. Each case is a real one: approve, reject, part of an order, the customer cancelling at the same
// second, the internet gone when the cloud is asked, its reply lost after it approved, and every refusal saving nothing.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { randomUUID } from "node:crypto";
import pg from "pg";
import { openDatabase, type Database } from "../database/db.ts";
import { readCatalog } from "../database/schema.ts";
import { createHandler } from "../tablets/server.ts";
import { createOrders, keepOrdersLive, type Orders } from "./orders.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";
import { signJwt } from "../tablets/jwt.ts";

const DB_URL = process.env.FASOLYA_DEV_DB_URL, ADMIN_URL = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !DB_URL || !ADMIN_URL ? "set FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
const KEY = "test-local-key-".padEnd(48, "x");

/** A waiting row on the pretend cloud. */
type Row = { id: number; id_business: number; order_group: string; status: string; id_product: number; quantity: number; note: string | null;
  price_shown: number; order_type: "on_site" | "takeaway" | "delivery"; id_customer: string | null; id_reservation: number | null;
  delivery_phone: string | null; delivery_address: string | null; is_gift_wish: boolean; id_customer_gifter: string | null;
  id_reservation_gifter: number | null; id_staff_approved?: number | null; approved_at?: string | null; rejected_reason?: string | null };

const rows: Row[] = [];
const reads: { table: string; search: string }[] = [];
const cloudState = { business: 1 as number | null, down: false, downOnSet: false, loseReply: false, beforeSet: null as null | (() => void | Promise<void>) };
// the real ids of the dev database persist between runs, so every waiting order gets an id never used before
let nextId = Date.now() * 1000;   // by the millisecond: two runs in the same second must not share ids

const fakeCloud: Cloud = {
  businessId: () => cloudState.business,
  putPhoto: async () => { throw new Error("no photos in this test"); },
  getPhoto: async () => null,
  removePhotos: async () => undefined,
  async read(table, search) {
    if (cloudState.down) throw new CloudError("CLOUD_UNREACHABLE", 502);
    reads.push({ table, search: search.toString() });
    if (table !== "reservation_order_pending") return { status: 200, contentRange: null, body: "[]" };
    let out = rows.filter((r) => `eq.${r.id_business}` === search.get("id_business"));
    const g = search.get("order_group"), ids = search.get("id");
    if (g) out = out.filter((r) => `eq.${r.order_group}` === g);
    if (ids) { const set = new Set(ids.slice(4, -1).split(",").map(Number)); out = out.filter((r) => set.has(r.id)); }
    const status = search.get("status"), since = search.get("approved_at");
    if (status) out = out.filter((r) => `eq.${r.status}` === status);
    if (since) out = out.filter((r) => r.approved_at != null && r.approved_at >= since.slice(4));
    const limit = search.get("limit"), offset = Number(search.get("offset") ?? 0);
    if (limit) out = out.slice(offset, offset + Number(limit));
    return { status: 200, contentRange: null, body: JSON.stringify(out) };
  },
  async rpc<T>(name: string, body: Record<string, unknown>) {
    assert.equal(name, "set_pending_order_status");
    if (cloudState.down || cloudState.downOnSet) throw new CloudError("CLOUD_UNREACHABLE", 502);
    await cloudState.beforeSet?.();
    const items = body.p_items as { id: number; status: string; id_staff?: number; approved_at?: string; reason?: string }[];
    for (const x of items) {
      const r = rows.find((y) => y.id === x.id && y.id_business === cloudState.business);
      if (r && r.status === "pending") Object.assign(r, { status: x.status, id_staff_approved: x.id_staff ?? null, approved_at: x.approved_at ?? null, rejected_reason: x.reason ?? null });
    }
    if (cloudState.loseReply) throw new CloudError("CLOUD_UNREACHABLE", 502);   // saved on the cloud, the reply lost on the way back
    return items.map((x) => ({ id: x.id, status: rows.find((y) => y.id === x.id)?.status })) as T;
  },
  watch: () => () => undefined,
  fn: async () => { throw new Error("no cloud functions in this test"); },
};

/** The same shop PC after a restart: only its database is left. */
const afterRestart = () => createOrders({ db, cloud: fakeCloud });
let db: Database, server: Server, base = "", admin: pg.Client, orders: Orders, owner = "", waiter = "", adam = "";

before(async () => {
  if (skip) return;
  db = openDatabase(DB_URL!);
  admin = new pg.Client({ connectionString: ADMIN_URL });
  await admin.connect();
  const catalog = await readCatalog(db.catalog);
  orders = afterRestart();
  server = createServer(createHandler({ db, catalog, key: KEY, identity: () => ({ slug: "riva", type: "restaurant", ready: true }), appDir: "/nonexistent", orders }));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const ownerId = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  const now = Math.floor(Date.now() / 1000);
  owner = await signJwt(claimsFor(1, ownerId, now, randomUUID()), KEY);
  waiter = await signJwt(claimsFor(1, 1000, now, randomUUID()), KEY);   // take_orders, no online_orders
  adam = await signJwt(claimsFor(2, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 2 AND is_admin")).rows[0].id), now, randomUUID()), KEY);
  // the dev database keeps what earlier runs sold: the owner receives colas first, through the real function
  const stocked = await post("/rest/v1/rpc/receive_stock", { p_request_key: randomUUID(), p_id_product: 1000, p_quantity: 30, p_total_cost: 30 * 750,
    p_id_invoice: 1000 }, owner);
  assert.equal(stocked.status, 200, await stocked.text());
});
after(async () => { if (skip) return; server.close(); await db.close(); await admin.end(); });

const post = (path: string, body: unknown, token: string) => fetch(base + path, { method: "POST",
  headers: { "content-type": "application/json", authorization: `Bearer ${token}` }, body: JSON.stringify(body) });
const approve = (group: string, rejected: { id: number; reason: string }[] = [], token = owner) =>
  post("/rest/v1/rpc/approve_online_order_cloud", { p_order_group: group, p_rejected: rejected }, token);
const codeOf = async (r: Response) => { const b = await r.json(); return b.details ? JSON.parse(b.details).code : b.code; };

/** A checkout on the pretend cloud: takeaway cola by default (Riva's product 1000 at 1,500). */
function order(lines: Partial<Row>[] = [{}], common: Partial<Row> = {}) {
  const group = randomUUID(), customer = randomUUID();
  const made = lines.map((l) => {
    const r: Row = { id: ++nextId, id_business: 1, order_group: group, status: "pending", id_product: 1000, quantity: 1, note: null, price_shown: 1500,
      order_type: "takeaway", id_customer: customer, id_reservation: null, delivery_phone: null, delivery_address: null, is_gift_wish: false,
      id_customer_gifter: null, id_reservation_gifter: null, ...common, ...l };
    rows.push(r);
    return r;
  });
  return { group, rows: made, customer };
}
const linesOn = async (ids: number[]) => (await admin.query(
  `SELECT id, id_reservation, id_customer::text, price_sell, quantity::float AS quantity, is_deleted, id_staff, id_reservation_order_pending AS id_pending
     FROM public.reservation_order WHERE id_business = 1 AND id_reservation_order_pending = ANY ($1::bigint[]) ORDER BY id_reservation_order_pending`, [ids])).rows;
const reset = () => { cloudState.down = false; cloudState.downOnSet = false; cloudState.loseReply = false; cloudState.beforeSet = null; cloudState.business = 1; };

test("approve: the lines go on one new bill with the cloud's values; the cloud hears it, as approved by this staff member", { skip }, async () => {
  reset();
  const o = order([{ quantity: 2, note: "no ice" }]);
  const r = await approve(o.group);
  assert.equal(r.status, 200);
  const body = await r.json();
  const [line] = await linesOn([o.rows[0].id]);
  assert.equal(Number(line.id_reservation), body.id_reservation);
  // one line per batch the stock comes from, and only the first keeps the order's number (reservation_order_pending_key):
  // 2 colas are two lines of 1 when the oldest batch holds only one more, so the whole new bill is added up
  const { quantity } = (await admin.query("SELECT sum(quantity)::float AS quantity FROM public.reservation_order WHERE id_business = 1 AND id_reservation = $1", [body.id_reservation])).rows[0];
  assert.deepEqual({ customer: line.id_customer, price: Number(line.price_sell), quantity }, { customer: o.customer, price: 1500, quantity: 2 });
  assert.equal(o.rows[0].status, "approved");
  assert.equal(o.rows[0].id_staff_approved, Number(line.id_staff));
});

test("refused: values from the tablet, no permission, another business's tablet, an order no longer waiting; nothing saved", { skip }, async () => {
  reset();
  const o = order();
  const extra = await post("/rest/v1/rpc/approve_online_order_cloud", { p_order_group: o.group, p_lines: [{ id_product: 1000, price_shown: 1 }] }, owner);
  assert.equal(await codeOf(extra), "PGRST202", "the tablet never sends the lines");
  assert.equal(await codeOf(await approve(o.group, [], waiter)), "NO_PERMISSION", "a waiter without online_orders");
  assert.equal(await codeOf(await approve(o.group, [], adam)), "NO_PERMISSION", "this PC serves Riva only");
  assert.equal(await codeOf(await approve("not-a-group")), "INVALID_VALUE");
  assert.equal(await codeOf(await approve(o.group, [{ id: 1, reason: "x" }])), "INVALID_VALUE", "a line of another order");
  assert.equal(await codeOf(await approve(o.group, [{ id: o.rows[0].id, reason: "  " }])), "NOTE_REQUIRED");
  o.rows[0].status = "cancelled";
  assert.equal(await codeOf(await approve(o.group)), "ORDER_NOT_PENDING", "the customer cancelled it");
  assert.equal(await codeOf(await approve(randomUUID())), "ORDER_NOT_PENDING", "no such order");
  assert.deepEqual(await linesOn([o.rows[0].id]), [], "nothing on a bill");
  const wish = order([{ is_gift_wish: true, order_type: "on_site" }]);
  assert.equal(await codeOf(await approve(wish.group)), "ORDER_NOT_PENDING", "a wish nobody gifted is no order (GIFT WISH RULE)");
});

test("part of an order: the ticked line on the bill, the unticked one rejected with its reason", { skip }, async () => {
  reset();
  const o = order([{}, { id_product: 1001, price_shown: 15000 }]);
  assert.equal((await approve(o.group, [{ id: o.rows[1].id, reason: "out of burgers" }])).status, 200);
  assert.deepEqual((await linesOn(o.rows.map((r) => r.id))).map((l) => Number(l.id_pending)), [o.rows[0].id]);
  assert.deepEqual(o.rows.map((r) => [r.status, r.rejected_reason]), [["approved", null], ["rejected", "out of burgers"]]);
});

test("reject: every line unticked, nothing on a bill", { skip }, async () => {
  reset();
  const o = order();
  const r = await approve(o.group, [{ id: o.rows[0].id, reason: "closed early" }]);
  assert.equal(r.status, 200);
  assert.equal((await r.json()).id_reservation, undefined, "no bill");
  assert.equal(o.rows[0].status, "rejected");
});

// before, a dish still waiting could not be answered once the rest of its order was accepted ("handled already"), and it waited 30
// minutes to expire. Example: the shop PC's database restarted as staff accepted Sara's grill and refused the cake: the grill was on
// the bill, the cake still waiting, and no tablet could refuse it
test("a dish still waiting after the rest of its order was accepted: staff answer it on its own; accepted, it joins the same bill", { skip }, async () => {
  reset();
  const o = order([{}, { quantity: 2 }, { quantity: 3 }]);
  const later = o.rows.slice(1);
  for (const r of later) r.order_group = randomUUID();   // only the first is answered at first
  assert.equal((await approve(o.group)).status, 200);
  for (const r of later) r.order_group = o.group;
  assert.deepEqual(o.rows.map((r) => r.status), ["approved", "pending", "pending"]);
  assert.equal(await codeOf(await approve(o.group, [{ id: o.rows[0].id, reason: "no" }])), "ORDER_NOT_PENDING", "a dish already accepted is not refused");
  const r = await approve(o.group, [{ id: o.rows[1].id, reason: "none left" }]);
  assert.equal(r.status, 200, await r.clone().text());
  assert.deepEqual(o.rows.map((x) => [x.status, x.rejected_reason ?? null]), [["approved", null], ["rejected", "none left"], ["approved", null]]);
  const on = await linesOn(o.rows.map((x) => x.id));
  assert.deepEqual(on.map((l) => Number(l.id_pending)), [o.rows[0].id, o.rows[2].id]);
  assert.equal(on[1].id_reservation, on[0].id_reservation, "the order's own bill, never a second takeaway");
  assert.equal(await codeOf(await approve(o.group)), "ORDER_NOT_PENDING", "nothing left waiting");
});

// 0225: before, the dish still waiting was sent to the accepted dishes' bill even once it was paid and closed; a closed bill takes no
// line, so Accept failed "bill closed" and the PC then marked the dish expired. Example: Sara paid for her cola and left; her second
// cola, still waiting, could never be served
test("a dish still waiting after the rest of its order was paid and closed: accepted, it gets a bill of its own, never expired", { skip }, async () => {
  reset();
  const o = order([{}, { quantity: 2 }]);
  o.rows[1].order_group = randomUUID();   // only the first is answered at first
  const first = (await (await approve(o.group)).json()).id_reservation as number;
  o.rows[1].order_group = o.group;
  // as a real day runs: the kitchen finishes it, Sara picks it up and pays, the bill closes
  const track = Number((await admin.query("SELECT id FROM public.customer_order_tracking WHERE id_business = 1 AND id_reservation = $1", [first])).rows[0].id);
  assert.equal((await post("/rest/v1/rpc/set_order_status", { p_id_customer_order_tracking: track, p_status: "done" }, owner)).status, 200);
  const total = Number((await admin.query("SELECT final_total FROM public.reservation WHERE id_business = 1 AND id = $1", [first])).rows[0].final_total);
  const closed = await post("/rest/v1/rpc/close_bill", { p_request_key: randomUUID(), p_id_reservation: first, p_settle_way: "payment",
    p_amount: total, p_id_currency: 1000, p_payment_method: "cash" }, owner);
  assert.equal(closed.status, 200, await closed.clone().text());
  const r = await approve(o.group);
  assert.equal(r.status, 200, await r.clone().text());
  const second = (await r.json()).id_reservation as number;
  assert.notEqual(second, first, "a closed bill takes no line: a bill of its own");
  assert.deepEqual((await linesOn([o.rows[1].id])).map((l) => Number(l.id_reservation)), [second]);
  assert.equal(o.rows[1].status, "approved", "never expired");
});

// 0226: before, the dish still waiting joined the accepted dishes' bill as long as it was open, also once that order was done or
// on the road; its step never goes back to "preparing", so the dish was billed on an order that had left. Example: Sara's burger
// left with the driver; her fries, accepted late, were billed on it and stayed in the kitchen
test("a dish still waiting after the rest of its order is done: accepted, it gets a bill of its own, never the order that left", { skip }, async () => {
  reset();
  const o = order([{}, { quantity: 2 }]);
  o.rows[1].order_group = randomUUID();   // only the first is answered at first
  const first = (await (await approve(o.group)).json()).id_reservation as number;
  o.rows[1].order_group = o.group;
  // as a real day runs: the kitchen finishes it; it waits at the counter, not paid yet
  const track = Number((await admin.query("SELECT id FROM public.customer_order_tracking WHERE id_business = 1 AND id_reservation = $1", [first])).rows[0].id);
  assert.equal((await post("/rest/v1/rpc/set_order_status", { p_id_customer_order_tracking: track, p_status: "done" }, owner)).status, 200);
  const r = await approve(o.group);
  assert.equal(r.status, 200, await r.clone().text());
  const second = (await r.json()).id_reservation as number;
  assert.notEqual(second, first, "an order already done takes no line: a bill of its own");
  assert.deepEqual((await linesOn([o.rows[1].id])).map((l) => Number(l.id_reservation)), [second]);
  assert.equal(o.rows[1].status, "approved");
});

// owner, 2026-12-07: the cloud is the source of truth for an app order, so it answers before the bill. Before, the bill came
// first: Riva accepted Sara's burger as the internet dropped, the cloud expired the order 30 minutes later, and once the internet
// was back this PC took the cooked burger off table 4's bill
test("the internet is gone when the cloud is asked: nothing on a bill, nothing printed, the order still waits; refusing waits too", { skip }, async () => {
  reset();
  const o = order();
  cloudState.downOnSet = true;
  assert.equal(await codeOf(await approve(o.group)), "CLOUD_UNREACHABLE");
  assert.equal(await codeOf(await approve(o.group, [{ id: o.rows[0].id, reason: "closed early" }])), "CLOUD_UNREACHABLE");
  cloudState.downOnSet = false;
  assert.deepEqual(await linesOn([o.rows[0].id]), [], "never on a bill without the cloud's yes");
  assert.equal(o.rows[0].status, "pending");
  await orders.check();
  assert.deepEqual(await linesOn([o.rows[0].id]), [], "the cloud approved nothing: the check adds nothing");
  assert.equal((await approve(o.group)).status, 200, "accepted once the internet is back");
  assert.equal((await linesOn([o.rows[0].id])).length, 1);
});

test("the order expired on the cloud after it went on a bill: the dish stays on the bill", { skip }, async () => {
  reset();
  const o = order();
  assert.equal((await approve(o.group)).status, 200);
  o.rows[0].status = "expired";   // what the cloud showed before for an accept it never heard
  await orders.check();
  const [line] = await linesOn([o.rows[0].id]);
  assert.equal(line.is_deleted, false, "a dish on a bill is never taken off because of the cloud");
});

test("the cloud approves but its reply is lost: the check puts it on the bill, once, also after a restart; Accept again does it at once", { skip }, async () => {
  reset();
  const o = order([{ quantity: 2, note: "no ice" }]);
  cloudState.loseReply = true;
  assert.equal(await codeOf(await approve(o.group)), "CLOUD_UNREACHABLE");
  cloudState.loseReply = false;
  assert.equal(o.rows[0].status, "approved", "the cloud has it");
  assert.deepEqual(await linesOn([o.rows[0].id]), [], "the bill not yet");
  cloudState.down = true;
  assert.equal(await orders.waiting(), true, "the move back to the cloud waits for it");
  cloudState.down = false;
  await afterRestart().check();
  const on = await linesOn([o.rows[0].id]);
  assert.equal(on.length, 1, "on the bill, after a restart too: the two databases say it is missing, nothing else is kept");
  assert.equal(Number(on[0].id_staff), o.rows[0].id_staff_approved, "as the staff member who accepted it");
  await orders.check();
  assert.equal((await linesOn([o.rows[0].id])).length, 1, "never twice");

  // a waiter who taps Accept again does not wait for the check
  const p = order();
  cloudState.loseReply = true;
  await approve(p.group);
  cloudState.loseReply = false;
  const again = await approve(p.group);
  assert.equal(again.status, 200, await again.clone().text());
  assert.equal((await again.json()).id_reservation, Number((await linesOn([p.rows[0].id]))[0].id_reservation));
  assert.equal((await linesOn([p.rows[0].id])).length, 1);
});

test("a dish staff took off the bill is never put back: not by the check, a restart, nor Accept again", { skip }, async () => {
  reset();
  const o = order();
  cloudState.loseReply = true;
  await approve(o.group);
  cloudState.loseReply = false;
  await orders.check();
  const [line] = await linesOn([o.rows[0].id]);
  assert.equal(line.is_deleted, false, "setup: on the bill");
  const off = await post("/rest/v1/rpc/cancel_order_line", { p_id_reservation_order: Number(line.id), p_is_wasted: false, p_request_key: randomUUID() }, owner);
  assert.equal(off.status, 200, await off.clone().text());
  // before (0265, 0266): the check saw no line that counts and put it on the bill again, and the kitchen cooked it twice
  await orders.check();
  await afterRestart().check();
  assert.equal(await orders.waiting(), false, "nothing waits: it was placed");
  assert.deepEqual((await linesOn([o.rows[0].id])).map((l) => l.is_deleted), [true], "still only the cancelled line");
  assert.equal(await codeOf(await approve(o.group)), "ORDER_NOT_PENDING", "Accept again: nothing waits, nothing is added");
  assert.deepEqual((await linesOn([o.rows[0].id])).map((l) => l.is_deleted), [true]);
});

test("a dish the cloud approved more than 12 hours ago is not looked at", { skip }, async () => {
  reset();
  const o = order([{}], { status: "approved", id_staff_approved: 1000, approved_at: new Date(Date.now() - 13 * 60 * 60_000).toISOString() });
  await orders.check();
  assert.deepEqual(await linesOn([o.rows[0].id]), [], "the customer is long gone");
});

test("the cloud approved, then the bill refuses it (the table paid meanwhile): a card for staff who handle app orders", { skip }, async () => {
  reset();
  const opened = await (await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, owner)).json();
  const o = order([{ quantity: 2 }], { order_type: "on_site", id_reservation: opened.id_reservation });
  cloudState.loseReply = true;
  await approve(o.group);
  cloudState.loseReply = false;
  // as a real day runs: the table pays and leaves before the internet is back
  assert.equal((await post("/rest/v1/rpc/close_bill", { p_request_key: randomUUID(), p_id_reservation: opened.id_reservation }, owner)).status, 200);
  await assert.rejects(orders.check(), "the bill refuses it");
  assert.deepEqual(await linesOn([o.rows[0].id]), []);
  const cards = async (token = owner) => fetch(`${base}/orders/v1/conflicts`, { headers: { authorization: `Bearer ${token}` } });
  const mine = (await (await cards()).json() as { id_pending: number }[]).find((c) => c.id_pending === o.rows[0].id) as Record<string, unknown>;
  assert.deepEqual({ ...mine, product: (mine.product as { en: string }).en }, { id_pending: o.rows[0].id, id_reservation: opened.id_reservation,
    quantity: 2, product: "Cola", order_type: "on_site", place: null });
  assert.equal(await codeOf(await cards(waiter)), "NO_PERMISSION", "a waiter without online_orders");
  assert.equal(await codeOf(await cards(adam)), "NO_PERMISSION", "this PC serves Riva only");
  assert.equal((await fetch(`${base}/orders/v1/conflicts`)).status, 401, "no login");
  assert.equal((await post("/orders/v1/conflicts/keep", { id_pending: o.rows[0].id }, owner)).status, 405);
  const restarted = afterRestart();
  await restarted.check().catch(() => undefined);
  assert.ok(restarted.stuck().some((x) => x.row.id === o.rows[0].id), "a restart finds it again from the two databases");
  assert.equal(await restarted.waiting(), false, "a dish the bill refused never holds the move back to the cloud");
});

test("SYNC_LOCKDOWN on an unplaced approved order holds the move until unlocked and never marks it stuck (0443)", { skip }, async () => {
  reset();
  const o = order([{ quantity: 1 }]);
  cloudState.loseReply = true;
  await approve(o.group);
  cloudState.loseReply = false;
  assert.deepEqual(await linesOn([o.rows[0].id]), [], "setup: approved on the cloud, not on a local bill yet");
  await admin.query("UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1");
  try {
    assert.equal(await orders.waiting(), true, "SYNC_LOCKDOWN holds the move back to the cloud");
    assert.ok(!orders.stuck().some((x) => x.row.id === o.rows[0].id), "never marked as a dish conflict");
  } finally {
    await admin.query("UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1");
  }
  assert.equal(await orders.waiting(), false, "once unlocked, the dish goes on a bill and waiting clears");
  assert.equal((await linesOn([o.rows[0].id])).length, 1, "on the bill once lockdown lifted");
});

test("the customer cancels, or the order expires, at the same second: never on the bill, the stock never moves, the waiter is told", { skip }, async () => {
  reset();
  const o = order();
  cloudState.beforeSet = () => { o.rows[0].status = "cancelled"; };
  assert.equal(await codeOf(await approve(o.group)), "CUSTOMER_CANCELLED");
  assert.deepEqual(await linesOn([o.rows[0].id]), [], "no line, not even a cancelled one");
  // part of an order: the rest goes on the bill, the waiter still hears it
  reset();
  const p = order([{}, {}]);
  cloudState.beforeSet = () => { p.rows[1].status = "cancelled"; };
  assert.equal(await codeOf(await approve(p.group)), "CUSTOMER_CANCELLED");
  assert.deepEqual((await linesOn(p.rows.map((r) => r.id))).map((l) => Number(l.id_pending)), [p.rows[0].id]);
  // it ran out of time at that second: said so, never "the customer cancelled" (before: CUSTOMER_CANCELLED)
  reset();
  const e = order();
  cloudState.beforeSet = () => { e.rows[0].status = "expired"; };
  assert.equal(await codeOf(await approve(e.group)), "ORDER_EXPIRED");
  assert.deepEqual(await linesOn([e.rows[0].id]), [], "an expired order is never on the bill");
  // sent again by the customer and accepted: it is cooked, once
  reset();
  o.rows[0].status = "pending";
  assert.equal((await approve(o.group)).status, 200);
  assert.equal((await linesOn([o.rows[0].id])).length, 1);
});

test("refused by this PC's own database (the price changed, not enough stock): the cloud is not touched", { skip }, async () => {
  reset();
  const q = order([{ price_shown: 1 }, {}]);
  assert.equal(await codeOf(await approve(q.group, [{ id: q.rows[1].id, reason: "no ice" }])), "PRICE_CHANGED");
  const r = order([{ quantity: 1_000_000 }]);
  assert.equal(await codeOf(await approve(r.group)), "INSUFFICIENT_STOCK");
  assert.deepEqual([...q.rows, ...r.rows].map((x) => x.status), ["pending", "pending", "pending"], "still waiting whole, so staff can answer it");
  assert.deepEqual(await linesOn([...q.rows, ...r.rows].map((x) => x.id)), [], "the try saved nothing");
});

test("the order's own bill is already closed here: refused, and the order ends at once on the cloud", { skip }, async () => {
  reset();
  const opened = await (await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, owner)).json();
  const closed = await post("/rest/v1/rpc/close_bill", { p_request_key: randomUUID(), p_id_reservation: opened.id_reservation }, owner);
  assert.equal(closed.status, 200, "an empty bill closes");
  const o = order([{}], { order_type: "on_site", id_reservation: opened.id_reservation });
  assert.equal(await codeOf(await approve(o.group)), "BILL_CLOSED");
  assert.equal(o.rows[0].status, "expired", "it leaves the staff's list and the customer's app says why");
  assert.deepEqual(await linesOn([o.rows[0].id]), []);
});

test("reads: passed on to the cloud for this business only, with the staff policy's own limits", { skip }, async () => {
  reset();
  reads.length = 0;
  const select = "id,product:product!reservation_order_pending_product_fkey(name),bill:reservation!reservation_order_pending_bill_fkey(place(number))";
  const ok = await fetch(`${base}/rest/v1/reservation_order_pending?select=${encodeURIComponent(select)}&status=eq.pending&order=created_at`,
    { headers: { authorization: `Bearer ${owner}` } });
  assert.equal(ok.status, 200);
  const sent = new URLSearchParams(reads[0].search);
  assert.equal(sent.get("id_business"), "eq.1");
  assert.equal(sent.get("and"), "(or(is_gift_wish.eq.false,id_customer_gifter.not.is.null))", "a wish nobody gifted stays hidden");
  assert.equal(sent.get("select"), select);
  reads.length = 0;
  assert.deepEqual(await (await fetch(`${base}/rest/v1/reservation_order_pending?select=id`, { headers: { authorization: `Bearer ${waiter}` } })).json(), [],
    "without online_orders: no rows, as on the cloud");
  assert.equal(reads.length, 0, "and the cloud is not even asked");
  const joined = await fetch(`${base}/rest/v1/reservation_order_pending?select=id,staff(username)`, { headers: { authorization: `Bearer ${owner}` } });
  assert.equal((await joined.json()).code, "PGRST100", "only the dish, the bill and its table may be joined");
  const nick = await fetch(`${base}/rest/v1/customer?select=id,nickname&id=in.(${randomUUID()})`, { headers: { authorization: `Bearer ${waiter}` } });
  assert.equal(nick.status, 200, "any staff member reads nicknames, as on the cloud");
  assert.equal(new URLSearchParams(reads.at(-1)!.search).get("id_business"), null, "a customer belongs to no business");
  cloudState.down = true;
  assert.equal(await codeOf(await fetch(`${base}/rest/v1/reservation_order_pending?select=id`, { headers: { authorization: `Bearer ${owner}` } })), "CLOUD_UNREACHABLE");
  cloudState.business = null;
  assert.equal(await codeOf(await fetch(`${base}/rest/v1/reservation_order_pending?select=id`, { headers: { authorization: `Bearer ${owner}` } })), "CLOUD_NOT_PAIRED");
  assert.equal(await codeOf(await approve(randomUUID())), "CLOUD_NOT_PAIRED");
  const write = await fetch(`${base}/rest/v1/reservation_order_pending`, { method: "POST", headers: { authorization: `Bearer ${owner}` }, body: "{}" });
  assert.equal(await codeOf(write), "RPC_ONLY", "never written through the PC");
});

test("live: a change on the cloud reaches this business's screens; a reconnection reads again and runs the check", { skip }, async () => {
  reset();
  let change: ((op: "INSERT" | "UPDATE" | "DELETE") => void) | null = null, connected: (() => void) | null = null;
  const told: unknown[] = [];
  let checks = 0;
  const stop = keepOrdersLive({ ...fakeCloud, watch: (_t, c, k) => { change = c; connected = k; return () => undefined; } },
    { ...orders, check: async () => { checks++; } }, (c) => told.push(c));
  change!("INSERT");
  connected!();
  assert.deepEqual(told, [{ id_business: 1, table: "reservation_order_pending", op: "INSERT" }, { id_business: 1, table: "reservation_order_pending", op: "UPDATE" }]);
  assert.equal(checks, 1);
  stop();
});

test("per-product lock prevents table send_order from stealing the last unit during Step 2 (no conflict card, no ghost bill)", { skip }, async () => {
  reset();
  // Read current Cola (1000) stock so the test works regardless of how many units earlier runs left
  const curLeft = Number((await admin.query("SELECT item_left FROM public.product WHERE id_business = 1 AND id = 1000")).rows[0].item_left);
  const opened = await (await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, owner)).json();
  const o = order([{ id_product: 1000, quantity: curLeft }]);
  let tableSend: Promise<Response> | null = null;
  cloudState.beforeSet = async () => {
    // Launch a table send_order for the exact same last units while Step 2 is talking to the cloud
    tableSend = post("/rest/v1/rpc/send_order", {
      p_request_key: randomUUID(),
      p_id_reservation: opened.id_reservation,
      p_lines: [{ id_product: 1000, quantity: 1 }],
    }, owner);
    await new Promise((r) => setTimeout(r, 30));
  };
  const approved = await approve(o.group);
  assert.equal(approved.status, 200, await approved.clone().text());
  const sent = await tableSend!;
  assert.equal(await codeOf(sent), "INSUFFICIENT_STOCK", "table send_order waited for online approval and cleanly saw 0 left");
  assert.equal((await linesOn([o.rows[0].id])).length, 1, "online order placed cleanly");
  assert.equal(orders.stuck().some((s) => s.row.id === o.rows[0].id), false, "no conflict card created");

  // Restock so later tests or runs still have Colas, and verify a permanently refused stuck dish never resurrects on restock
  const o2 = order([{ id_product: 1000, quantity: 1 }]);
  o2.rows[0].status = "approved";
  o2.rows[0].id_staff_approved = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  o2.rows[0].approved_at = new Date().toISOString();
  await assert.rejects(orders.check(), "with 0 left, check() refuses o2 and marks it stuck");
  assert.equal(orders.stuck().some((s) => s.row.id === o2.rows[0].id), true);
  assert.equal((await post("/rest/v1/rpc/receive_stock", { p_request_key: randomUUID(), p_id_product: 1000, p_quantity: 10, p_total_cost: 10 * 750,
    p_id_invoice: 1000 }, owner)).status, 200);
  await orders.check();
  assert.deepEqual(await linesOn([o2.rows[0].id]), [], "restocking must never silently resurrect a stuck refused order");
});
