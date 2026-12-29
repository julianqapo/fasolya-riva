// shop-pc/server/src/tests/hybrid.int.test.ts — what a hybrid shop's tablets get through this PC (0184, 0185), against the
// development shop PC database (fasolya_dev, scripts/dev-setup.sh) and a pretend cloud:
//   - push: a tablet's "turn notifications on" passed on for the staff member this PC checked (push.ts);
//   - "Ask for the bill": a customer's ask taken from the cloud and marked on the bill here (bill-requests.ts);
//   - online payments: a customer's payment confirmed on the cloud put on the bill here, once, and a debt's on that debt
//     (online-payments.ts).
// Runs only when FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL are set; skipped otherwise.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { randomUUID } from "node:crypto";
import pg from "pg";
import { openDatabase, type Database } from "../database/db.ts";
import { readCatalog } from "../database/schema.ts";
import { createHandler } from "../tablets/server.ts";
import { createPushRelay } from "../cloud/push.ts";
import { keepBillRequests } from "../cloud/bill-requests.ts";
import { keepOnlinePayments } from "../cloud/online-payments.ts";
import { CloudError, type Cloud } from "../cloud/cloud.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";
import { signJwt } from "../tablets/jwt.ts";

const DB_URL = process.env.FASOLYA_DEV_DB_URL, ADMIN_URL = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !DB_URL || !ADMIN_URL ? "set FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
const KEY = "test-local-key-".padEnd(48, "x");

const calls: { name: string; body: Record<string, unknown> }[] = [];
type Paid = { id: number; id_reservation: number; amount: number; id_currency: number; provider: string; id_business_customer?: number | null };
const cloudState = { down: false, asks: [] as { id: number; id_reservation: number; requested_at: string }[], paid: [] as Paid[],
  marked: [] as { id: number; id_reservation_transaction: number | null }[], markFails: false };
let watched: { table: string; change: () => void; connected: () => void } | null = null;
const fakeCloud = {
  businessId: () => 1,
  async rpc<T>(name: string, body: Record<string, unknown>) {
    if (cloudState.down) throw new CloudError("CLOUD_UNREACHABLE", 502);
    calls.push({ name, body });
    if (name === "list_bill_requests") return cloudState.asks as T;
    if (name === "list_online_payments") return cloudState.paid as T;
    if (name === "mark_online_payments_taken") {
      if (cloudState.markFails) throw new CloudError("CLOUD_UNREACHABLE", 502);   // the internet dropped right after the bill got it
      const items = body.p_items as { id: number; id_reservation_transaction: number | null }[];
      cloudState.marked.push(...items);
      cloudState.paid = cloudState.paid.filter((p) => !items.some((i) => i.id === p.id));
      return { marked: items.length } as T;
    }
    if (name === "mark_bill_requests_sent") {
      const items = body.p_items as { id: number; requested_at: string }[];
      cloudState.asks = cloudState.asks.filter((a) => !items.some((i) => i.id === a.id && i.requested_at === a.requested_at));
      return { marked: items.length } as T;
    }
    return { saved: true } as T;
  },
  watch: (table: string, change: () => void, connected: () => void) => { watched = { table, change, connected }; return () => undefined; },
} as unknown as Cloud;

let db: Database, server: Server, base = "", admin: pg.Client, waiter = "", adam = "";

before(async () => {
  if (skip) return;
  db = openDatabase(DB_URL!);
  admin = new pg.Client({ connectionString: ADMIN_URL });
  await admin.connect();
  // a run stopped halfway may have left Riva's waiter switched off or her shop PC locked (the tests below put both back only in
  // their finally, which a stopped run never reaches): put back, or every request of this run is refused
  await admin.query("UPDATE public.staff SET is_active = true WHERE id_business = 1 AND id = 1000 AND NOT is_active");
  await admin.query("UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1 AND is_lockdown_mode");
  const catalog = await readCatalog(db.catalog);
  server = createServer(createHandler({ db, catalog, key: KEY, identity: () => ({ slug: "riva", type: "restaurant", ready: true }), appDir: "/nonexistent",
    push: createPushRelay({ db, cloud: fakeCloud }) }));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const now = Math.floor(Date.now() / 1000);
  waiter = await signJwt(claimsFor(1, 1000, now, randomUUID()), KEY);
  adam = await signJwt(claimsFor(2, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 2 AND is_admin")).rows[0].id), now, randomUUID()), KEY);
});
after(async () => { if (skip) return; server.close(); await db.close(); await admin.end(); });

const rpc = (name: string, body: unknown, token: string) => fetch(`${base}/rest/v1/rpc/${name}`, { method: "POST",
  headers: { "content-type": "application/json", authorization: `Bearer ${token}` }, body: JSON.stringify(body) });
const codeOf = async (r: Response) => { const b = await r.json(); return b.details ? JSON.parse(b.details).code : b.code; };
const sub = { p_endpoint: "https://fcm.googleapis.com/fcm/send/tablet-1", p_p256dh: "k", p_auth_secret: "a", p_language: "ar", p_app: "staff" };

test("push: a tablet's sign-up goes to the cloud for the staff member this PC checked, and its own fields only", { skip }, async () => {
  calls.length = 0;
  const r = await rpc("save_push_subscription", sub, waiter);
  assert.equal(r.status, 200, await r.clone().text());
  assert.deepEqual(calls, [{ name: "save_push_subscription_server", body: { p_id_staff: 1000, p_endpoint: sub.p_endpoint, p_p256dh: "k",
    p_auth_secret: "a", p_language: "ar" } }], "for the waiter, never a staff member the tablet names");
  assert.equal((await rpc("remove_push_subscription", { p_endpoint: sub.p_endpoint, p_app: "staff" }, waiter)).status, 200);
  assert.deepEqual(calls[1], { name: "remove_push_subscription_server", body: { p_id_staff: 1000, p_endpoint: sub.p_endpoint } });
  calls.length = 0;
  assert.equal(await codeOf(await rpc("save_push_subscription", { ...sub, p_id_staff: 5 }, waiter)), "PGRST202", "no staff member from the tablet");
  assert.equal(await codeOf(await rpc("save_push_subscription", { ...sub, p_app: "customer" }, waiter)), "INVALID_VALUE", "the staff app only");
  assert.equal(await codeOf(await rpc("save_push_subscription", sub, adam)), "NO_PERMISSION", "this PC serves Riva only");
  assert.equal((await rpc("save_push_subscription", sub, "not-a-login")).status, 401, "no login");
  // switched off since logging in: the login still verifies, the database says log in again
  await admin.query("UPDATE public.staff SET is_active = false WHERE id_business = 1 AND id = 1000");
  try {
    assert.equal(await codeOf(await rpc("save_push_subscription", sub, waiter)), "LOGIN_AGAIN", "a switched-off staff member");
  } finally { await admin.query("UPDATE public.staff SET is_active = true WHERE id_business = 1 AND id = 1000"); }
  assert.deepEqual(calls, [], "nothing reached the cloud");
  cloudState.down = true;
  try { assert.equal(await codeOf(await rpc("save_push_subscription", sub, waiter)), "CLOUD_UNREACHABLE", "no internet: the switch says so"); }
  finally { cloudState.down = false; }
});

test("Ask for the bill: the customer's ask lights the bill here, is marked taken on the cloud, and waits while it cannot be marked", { skip }, async () => {
  const owner = await signJwt(claimsFor(1, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id),
    Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const open = await (await rpc("open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, owner)).json();
  const bill = Number(open.id_reservation);
  const lit = async () => (await admin.query("SELECT bill_requested_at FROM public.reservation WHERE id_business = 1 AND id = $1", [bill])).rows[0].bill_requested_at;
  const at = new Date(Date.now() - 60_000).toISOString();
  cloudState.asks = [{ id: 71, id_reservation: bill, requested_at: at }, { id: 72, id_reservation: 99999999, requested_at: at }];
  const asks = keepBillRequests({ db, cloud: fakeCloud, everyMs: 3_600_000, log: () => undefined });
  try {
    assert.equal(watched?.table, "join_table", "one cloud subscription for the seats");
    await asks.check();
    assert.ok(await lit(), "bill lit: the Floor shows Wants bill");
    assert.deepEqual(cloudState.asks, [], "both marked taken (a bill no longer here has nothing to light)");
    // moving back to the cloud (locked): the ask is not taken, so the next look tries it again
    const bill2 = Number((await (await rpc("open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, owner)).json()).id_reservation);
    cloudState.asks = [{ id: 73, id_reservation: bill2, requested_at: at }];
    await admin.query("UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1");
    try { await asks.check(); } finally { await admin.query("UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1"); }
    assert.equal(cloudState.asks.length, 1, "still waiting on the cloud");
    watched!.change();   // a seat changed on the cloud: look now
    await asks.check();
    assert.deepEqual(cloudState.asks, [], "taken on the next look");
    // no internet: nothing breaks, it looks again later
    cloudState.down = true;
    await asks.check();
    cloudState.down = false;
  } finally { asks.stop(); }
  // this PC's clock 20 minutes behind the cloud's: the ask, 20 minutes "ahead" by this clock, still lights the bill, dated on
  // this PC's clock (the audit's 11; before, the database refused it as from the future and the table never showed Wants bill)
  const bill3 = Number((await (await rpc("open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, owner)).json()).id_reservation);
  const cloudAt = Date.now() + 20 * 60_000 - 30_000;
  cloudState.asks = [{ id: 74, id_reservation: bill3, requested_at: new Date(cloudAt).toISOString() }];
  const behind = keepBillRequests({ db, cloud: fakeCloud, everyMs: 3_600_000, log: () => undefined, pcAheadMs: () => -20 * 60_000 });
  try {
    await behind.check();
    const at3 = (await admin.query("SELECT bill_requested_at FROM public.reservation WHERE id_business = 1 AND id = $1", [bill3])).rows[0].bill_requested_at;
    assert.ok(at3, "lit, although the ask is 20 minutes ahead of this clock");
    assert.ok(Math.abs(new Date(at3).getTime() - (cloudAt - 20 * 60_000)) < 1_000, "dated on this PC's clock");
    assert.deepEqual(cloudState.asks, [], "marked taken on the cloud, with the time as it came");
  } finally { behind.stop(); }
});

// ONLINE PAYMENT GATEWAY RULE point 12 (owner, 2026-12-13): a customer pays their debt from the app. Before 0320 the shop PC put it
// on the debt's closed bill as a bill's payment, which a closed bill refuses: the money reached no row and the debt stayed owed.
test("Online payments: a debt paid online goes on that debt here once; one bigger than what is still owed goes on none", { skip }, async () => {
  const owner = await signJwt(claimsFor(1, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id),
    Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const call = async (fn: string, body: object) => {
    const r = await rpc(fn, body, owner);
    assert.equal(r.status, 200, `${fn}: ${await r.clone().text()}`);
    return await r.json();
  };
  const bill = Number((await call("open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" })).id_reservation);
  // the seeded Burger (sql_test/01_two_businesses.sql), which has its price. Why not the first product: the dev database also
  // keeps the products other work made, numbered from 1 and with no price (Basmati rice, PRICE_MISSING)
  const product = 1001;
  await call("send_order", { p_request_key: randomUUID(), p_id_reservation: bill, p_lines: [{ id_product: product, quantity: 1 }] });
  // the kitchen says it is ready, as a real day runs, so the takeaway may close
  for (const t of (await admin.query("SELECT id FROM public.customer_order_tracking WHERE id_business = 1 AND id_reservation = $1", [bill])).rows)
    await call("set_order_status", { p_id_customer_order_tracking: Number(t.id), p_status: "done" });
  const ahmed = Number((await call("find_or_create_business_customer", { p_name: `Ahmed ${randomUUID().slice(0, 8)}` })).id);
  await call("close_bill", { p_request_key: randomUUID(), p_id_reservation: bill, p_settle_way: "debt", p_id_business_customer: ahmed });
  const debt = async () => Number((await admin.query("SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = $1", [ahmed])).rows[0].debt);
  const owed = await debt();
  assert.ok(owed > 1, "the whole bill is Ahmed's debt");
  const cur = Number((await admin.query("SELECT id FROM public.currency WHERE id_business = 1 AND is_base")).rows[0].id);
  const rows = async () => (await admin.query(`SELECT id, type, payment_method, amount::float AS amount, id_staff, note FROM public.reservation_transaction
    WHERE id_business = 1 AND id_reservation = $1 AND type = 'debt_payment' ORDER BY id`, [bill])).rows;
  const pay = 8_000_000 + Math.floor(Math.random() * 1_000_000);
  cloudState.paid = [{ id: pay, id_reservation: bill, amount: owed - 1, id_currency: cur, provider: "zaincash", id_business_customer: ahmed }];
  cloudState.marked = [];
  const paid = keepOnlinePayments({ db, cloud: fakeCloud, everyMs: 3_600_000, log: () => undefined });
  try {
    cloudState.markFails = true;   // the internet drops right after the debt got it
    await paid.check();
    cloudState.markFails = false;
    await paid.check();
    const r = await rows();
    assert.equal(r.length, 1, "taken again: one debt payment, never two");
    assert.deepEqual({ ...r[0], id: undefined }, { id: undefined, type: "debt_payment", payment_method: "card", amount: owed - 1, id_staff: null,
      note: `ZainCash · online payment ${pay}` });
    assert.equal(await debt(), 1, "the debt went down by what was paid online");
    assert.equal(Number((await admin.query("SELECT paid - final_total AS d FROM public.reservation WHERE id_business = 1 AND id = $1", [bill])).rows[0].d), 0,
      "the closed bill still balances");
    // 1 is still owed; a payment of 5 (the cashier took cash meanwhile) records an overpayment row on the reservation locally (0426, 0429)
    cloudState.paid = [{ id: pay + 1, id_reservation: bill, amount: 5, id_currency: cur, provider: "qicard", id_business_customer: ahmed }];
    await paid.check();
    assert.equal((await rows()).length, 1, "nothing more on the debt");
    assert.equal(await debt(), 1);
    const over = (await admin.query(`SELECT id, type, payment_method, amount::float AS amount, id_staff FROM public.reservation_transaction
      WHERE id_business = 1 AND id_reservation = $1 AND type = 'overpayment' ORDER BY id`, [bill])).rows;
    assert.equal(over.length, 1, "overpayment recorded locally for Corrections");
    assert.equal(over[0].amount, 5);
    assert.deepEqual(cloudState.marked.at(-1), { id: pay + 1, id_reservation_transaction: Number(over[0].id) }, "cloud told the local overpayment row");
  } finally { paid.stop(); }
});

test("Online payments: a payment confirmed on the cloud goes on the bill here once, even when the cloud never heard it was taken", { skip }, async () => {
  const owner = await signJwt(claimsFor(1, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id),
    Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const bill = Number((await (await rpc("open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, owner)).json()).id_reservation);
  // the seeded Burger (sql_test/01_two_businesses.sql), which has its price. Why not the first product: the dev database also
  // keeps the products other work made, numbered from 1 and with no price (Basmati rice, PRICE_MISSING)
  const product = 1001;
  const sent = await rpc("send_order", { p_request_key: randomUUID(), p_id_reservation: bill, p_lines: [{ id_product: product, quantity: 1 }] }, owner);
  assert.equal(sent.status, 200, await sent.clone().text());
  const cur = Number((await admin.query("SELECT id FROM public.currency WHERE id_business = 1 AND is_base")).rows[0].id);
  const rows = async () => (await admin.query("SELECT id, payment_method, amount::float AS amount, id_staff, note FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = $1 ORDER BY id", [bill])).rows;
  // a payment id no earlier run used: the key made from it is the shop PC's memory of having taken it
  const pay = 9_000_000 + Math.floor(Math.random() * 1_000_000);
  cloudState.paid = [{ id: pay, id_reservation: bill, amount: 1000, id_currency: cur, provider: "zaincash" },
    { id: pay + 1, id_reservation: 99999999, amount: 500, id_currency: cur, provider: "qicard" }];
  cloudState.marked = [];
  const paid = keepOnlinePayments({ db, cloud: fakeCloud, everyMs: 3_600_000, log: () => undefined });
  try {
    // the internet drops right after the bill got it: the cloud still lists it
    cloudState.markFails = true;
    await paid.check();
    cloudState.markFails = false;
    assert.equal((await rows()).length, 1, "on the bill");
    assert.equal(cloudState.paid.length, 2, "the cloud never heard: still listed");
    await paid.check();
    const r = await rows();
    assert.equal(r.length, 1, "taken again: still one payment, never two");
    assert.deepEqual({ ...r[0], id: undefined }, { id: undefined, payment_method: "card", amount: 1000, id_staff: null, note: `ZainCash · online payment ${pay}` });
    assert.deepEqual(cloudState.marked, [{ id: pay, id_reservation_transaction: Number(r[0].id) }, { id: pay + 1, id_reservation_transaction: null }],
      "the cloud is told the row it made, and that the bill not here took nothing");
    assert.deepEqual(cloudState.paid, [], "nothing waits");
    // moving back to the cloud (locked): not taken, so the next look tries it again
    cloudState.paid = [{ id: pay + 2, id_reservation: bill, amount: 200, id_currency: cur, provider: "fastpay" }];
    await admin.query("UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 1");
    try { await paid.check(); } finally { await admin.query("UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 1"); }
    assert.equal(cloudState.paid.length, 1, "still waiting on the cloud");
    await paid.check();
    assert.equal((await rows()).length, 2, "taken on the next look");
    // no internet: nothing breaks, it looks again later
    cloudState.down = true;
    await paid.check();
    cloudState.down = false;
  } finally { paid.stop(); }
});
