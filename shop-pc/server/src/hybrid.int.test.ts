// shop-pc/server/src/hybrid.int.test.ts — what a hybrid shop's tablets get through this PC (0184, 0185), against the
// development shop PC database (fasolya_dev, scripts/dev-setup.sh) and a pretend cloud:
//   - push: a tablet's "turn notifications on" passed on for the staff member this PC checked (push.ts);
//   - "Ask for the bill": a customer's ask taken from the cloud and marked on the bill here (bill-requests.ts).
// Runs only when FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL are set; skipped otherwise.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { randomUUID } from "node:crypto";
import pg from "pg";
import { openDatabase, type Database } from "./db.ts";
import { readCatalog } from "./schema.ts";
import { createHandler } from "./server.ts";
import { ALLOWED_FUNCTIONS } from "./allowlist.ts";
import { createPushRelay } from "./push.ts";
import { keepBillRequests } from "./bill-requests.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { claimsFor } from "../../../cloud/functions/staff-login/login.ts";
import { signJwt } from "./jwt.ts";

const DB_URL = process.env.FASOLYA_DEV_DB_URL, ADMIN_URL = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !DB_URL || !ADMIN_URL ? "set FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
const KEY = "test-local-key-".padEnd(48, "x");

const calls: { name: string; body: Record<string, unknown> }[] = [];
const cloudState = { down: false, asks: [] as { id: number; id_reservation: number; requested_at: string }[] };
let watched: { table: string; change: () => void; connected: () => void } | null = null;
const fakeCloud = {
  businessId: () => 1,
  async rpc<T>(name: string, body: Record<string, unknown>) {
    if (cloudState.down) throw new CloudError("CLOUD_UNREACHABLE", 502);
    calls.push({ name, body });
    if (name === "list_bill_requests") return cloudState.asks as T;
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
  const catalog = await readCatalog(db.catalog, ALLOWED_FUNCTIONS);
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
const sub = { p_endpoint: "https://push.example/tablet-1", p_p256dh: "k", p_auth_secret: "a", p_language: "ar", p_app: "staff" };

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
  // switched off since logging in: the login still verifies, the database says no
  await admin.query("UPDATE public.staff SET is_active = false WHERE id_business = 1 AND id = 1000");
  try {
    assert.equal(await codeOf(await rpc("save_push_subscription", sub, waiter)), "NO_PERMISSION", "a switched-off staff member");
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
});
