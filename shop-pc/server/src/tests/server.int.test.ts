// shop-pc/server/src/tests/server.int.test.ts — the whole server against the development shop PC database (fasolya_dev, built by
// scripts/dev-setup.sh: Riva and Adam with the same ids). Runs only when FASOLYA_DEV_DB_URL (the server's login) and
// FASOLYA_DEV_ADMIN_URL (the database owner, for checking what was saved) are set; skipped otherwise, e.g. in a commit on
// a computer without that database. Each case is what a tablet could really send, allowed or refused.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { createHash, randomUUID } from "node:crypto";
import pg from "pg";
import { DatabaseAway, openDatabase, type Database } from "../database/db.ts";
import { logProgramError } from "../cloud/errorlog.ts";
import { reportTo } from "../tablets/guard.ts";
import { toDbError } from "../../../../shared/services/supabase/errors.ts";
import { connect } from "node:net";
import { readCatalog } from "../database/schema.ts";
import { createHandler } from "../tablets/server.ts";
import { readFileSync } from "node:fs";
import { CLOUD_ONLY_FUNCTIONS, RELAYED_FUNCTIONS } from "../tablets/cloud-calls.ts";
import { createDebtRelay } from "../cloud/debts.ts";
import { createHistoryRelay } from "../cloud/history.ts";
import { createLatePaymentRelay } from "../cloud/online-payments.ts";
import { CloudError } from "../cloud/cloud.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";
import { signJwt, verifyJwt } from "../tablets/jwt.ts";
import { createLive, listen } from "../tablets/live.ts";
import { createClient } from "@supabase/supabase-js";
import { cloudSkip, startDevCloud } from "../../../../shared/services/supabase/dev-cloud.int.ts";

const DB_URL = process.env.FASOLYA_DEV_DB_URL, ADMIN_URL = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !DB_URL || !ADMIN_URL ? "set FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
const KEY = "test-local-key-".padEnd(48, "x");
let db: Database, server: Server, base = "", admin: pg.Client, live: ReturnType<typeof createLive>, listener: { close(): Promise<void> };

before(async () => {
  if (skip) return;
  db = openDatabase(DB_URL!);
  admin = new pg.Client({ connectionString: ADMIN_URL });
  await admin.connect();
  const catalog = await readCatalog(db.catalog);
  server = createServer(createHandler({ db, catalog, key: KEY, identity: () => ({ slug: "riva", type: "restaurant", ready: true }), appDir: "/nonexistent" }));
  live = createLive({ key: KEY });
  listener = listen(DB_URL!, live);
  server.on("upgrade", (req, socket, head) => live.upgrade(req, socket, head));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  // the dev database keeps what earlier runs sold: the owner receives colas first, through the real function
  const owner = await signJwt(claimsFor(1, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id),
    Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const stocked = await post("/rest/v1/rpc/receive_stock", { p_request_key: randomUUID(), p_id_product: 1000, p_quantity: 30, p_total_cost: 30 * 750,
    p_id_invoice: 1000 }, owner);
  if (stocked.status !== 200) throw new Error(`cannot stock the dev database: ${await stocked.text()}`);
});
after(async () => { if (skip) return; live.close(); await listener.close(); server.close(); await db.close(); await admin.end(); });

const post = (path: string, body: unknown, token?: string) => fetch(base + path, { method: "POST",
  headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) }, body: JSON.stringify(body) });
const get = (path: string, token?: string, headers: Record<string, string> = {}) =>
  fetch(base + path, { headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...headers } });
const loginAs = async (username = "waiter", password = "Waiter#2026", slug = "riva") =>
  post("/functions/v1/staff-login", { slug, username, password });
const token = async () => (await (await loginAs()).json()).token as string;

test("every function the staff app calls works here: a staff login may run it, or it is the cloud's or answered by the PC", { skip }, async () => {
  // the staff app's adapters (shared/services/supabase, the files its services.ts uses), as cloud-calls.test.ts reads them
  const dir = new URL("../../../../shared/services/supabase/", import.meta.url);
  const called = new Set<string>();
  for (const f of [...readFileSync(new URL("services.ts", dir), "utf8").matchAll(/from "\.\/([a-z-]+)\.ts"/g)].map((m) => m[1]))
    for (const m of readFileSync(new URL(`${f}.ts`, dir), "utf8").matchAll(/(?:\bcall|\.rpc)(?:<[^()]*?>)?\(\s*"([a-z_]+)"/g)) called.add(m[1]);
  const elsewhere = [...CLOUD_ONLY_FUNCTIONS, ...RELAYED_FUNCTIONS];
  const catalog = await readCatalog(db.catalog);
  assert.deepEqual([...called].filter((f) => !elsewhere.includes(f) && !catalog.functions.has(f)).sort(), [],
    "called by the staff app, but a staff login may not run it on the shop PC");
  assert.deepEqual(elsewhere.filter((f) => catalog.functions.has(f)), [], "routed to the cloud, yet also here");
});

test("what only the PC runs is never open to a tablet: the database refuses it to a staff login", { skip }, async () => {
  const catalog = await readCatalog(db.catalog);
  const t = await token();
  for (const f of ["approve_online_order", "check_staff_password", "apply_sync_batch", "run_daily_jobs", "log_system_error", "fn_place_order_line"]) {
    assert.equal(catalog.functions.has(f), false, f);
    assert.equal((await post(`/rest/v1/rpc/${f}`, {}, t)).status, 404, f);
  }
});

test("the server's database login has no rights of its own", { skip }, async () => {
  const r = (await admin.query(`SELECT rolsuper, rolinherit, rolbypassrls, rolcreaterole, rolcreatedb,
      ARRAY(SELECT g.rolname::text FROM pg_auth_members m JOIN pg_roles g ON g.oid = m.roleid WHERE m.member = r.oid ORDER BY 1) AS member_of
    FROM pg_roles r WHERE rolname = 'fasolya_server'`)).rows[0];
  assert.deepEqual(r, { rolsuper: false, rolinherit: false, rolbypassrls: false, rolcreaterole: false, rolcreatedb: false,
    member_of: ["authenticated", "fasolya_local_server", "fasolya_login"] });
});

test("login: the right password; a wrong one, another business's link name and a bad body get nothing", { skip }, async () => {
  const ok = await loginAs();
  assert.equal(ok.status, 200);
  const body = await ok.json();
  assert.equal(body.is_admin, false);
  assert.ok(body.expires_at - Date.now() / 1000 <= 12 * 3600);
  for (const [r, code] of [[await loginAs("waiter", "wrong#Pass1"), "WRONG_LOGIN"], [await loginAs("waiter", "Waiter#2026", "adam"), "WRONG_LOGIN"],
    [await post("/functions/v1/staff-login", { slug: "riva" }), "INVALID_VALUE"]] as const) {
    assert.equal((await r.json()).code, code);
  }
});

// the tablet's own name reaches the login check (LOGIN TRY LIMIT RULE point 7, 0400), so the PC knows the tablet at any address.
// Before: only the address was kept, and a tablet the router gave a new one was slowed while somebody guessed its username
test("a login with the tablet's name: its fingerprint is kept with the right login; what is no name changes nothing", { skip }, async () => {
  // the dev database keeps earlier runs' logins, so only this run's own name and the nameless rows' number are checked
  const name = `tablet-${randomUUID()}`, print = createHash("sha256").update(name).digest("hex");
  const kept = async () => (await admin.query("SELECT device FROM public.login_attempt WHERE organization_slug = 'riva' AND username = 'waiter' AND succeeded")).rows.map((r) => r.device as string | null);
  const login = (device: unknown, password = "Waiter#2026") => post("/functions/v1/staff-login", { slug: "riva", username: "waiter", password, device });
  assert.equal((await login(name)).status, 200);
  assert.equal((await login(name)).status, 200, "and again");
  assert.equal((await kept()).filter((d) => d === print).length, 1, "the fingerprint, once per tablet");
  assert.ok(!(await kept()).includes(name), "never the name");
  assert.equal((await login(name, "wrong#Pass1")).status, 401, "the name opens nothing");
  assert.equal((await login("short")).status, 200);
  const nameless = (await kept()).filter((d) => d === null).length;
  for (const odd of [5, null, { a: 1 }, "x".repeat(65), undefined])
    assert.equal((await login(odd)).status, 200, JSON.stringify(odd));
  assert.equal((await kept()).filter((d) => d === null).length, nameless, "what is no name is kept as no name, one row for this address");
  assert.equal((await kept()).filter((d) => d === print).length, 1, "and the named tablet stays known");
});

// the staff app on this PC's own address sends no link name (owner, 2026-12-05): this PC serves one business and uses its own.
// Before: the waiter had to type "riva" too, and a typo was "wrong login" although the password was right
test("login on this PC without a link name: its own business; a link name given is still checked", { skip }, async () => {
  const body = (slug?: unknown) => ({ ...(slug === undefined ? {} : { slug }), username: "waiter", password: "Waiter#2026" });
  for (const slug of [undefined, "", "   "]) {
    const r = await post("/functions/v1/staff-login", body(slug));
    assert.equal(r.status, 200, `link name ${JSON.stringify(slug)}: logged in to this PC's business`);
    const { token: t } = await r.json() as { token: string };
    const me = verifyJwt(t, KEY, Math.floor(Date.now() / 1000)) as { id_business?: number } | null;
    assert.equal(me?.id_business, 1, "Riva's login, never Adam's");
  }
  assert.equal((await (await post("/functions/v1/staff-login", body("adam"))).json()).code, "WRONG_LOGIN", "another business's link name");
  assert.equal((await (await post("/functions/v1/staff-login", { ...body(), password: "wrong#Pass1" })).json()).code, "WRONG_LOGIN");
  for (const bad of [body(5), body(null), { ...body(), username: "" }])
    assert.equal((await (await post("/functions/v1/staff-login", bad)).json()).code, "INVALID_VALUE", JSON.stringify(bad));
});

// a cloud business's PC passes the login on to the cloud, whose login needs the link name: the PC puts its own in. Against the
// development copy of the cloud (dev-cloud.int.ts: the real staff-login code on fasolya_dev_cloud, Riva and Adam)
test("cloud mode: a login without a link name reaches the cloud with this PC's own; another link name never leaves the PC", { skip: skip || cloudSkip }, async (t) => {
  const cloud = await startDevCloud();
  const pc = await anotherPc({ db: { asLogin: () => { throw new Error("this PC has no staff"); } } as never,
    identity: () => ({ slug: "riva", type: "restaurant", ready: true, mode: "cloud" }),
    cloud: { url: cloud.url, key: cloud.publishableKey, verify: () => null } });
  t.after(async () => { pc.close(); await cloud.close(); });
  const login = (b: object) => fetch(`${pc.url}/functions/v1/staff-login`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(b) });
  for (const slug of [undefined, ""]) {
    const r = await login({ ...(slug === undefined ? {} : { slug }), username: "waiter", password: "Waiter#2026" });
    assert.equal(r.status, 200, `link name ${JSON.stringify(slug)}: the cloud logged Riva's waiter in`);
    const claims = JSON.parse(Buffer.from(((await r.json()) as { token: string }).token.split(".")[1], "base64url").toString()) as { id_business?: number };
    assert.equal(claims.id_business, 1);
  }
  assert.equal((await (await login({ slug: "adam", username: "waiter", password: "Waiter#2026" })).json()).code, "WRONG_LOGIN");
});

test("reads: only Riva's rows, with joined rows, a count and a single row", { skip }, async () => {
  const t = await token();
  const places = await (await get("/rest/v1/place?select=id,id_business,number", t)).json();
  assert.ok(places.length >= 1 && places.every((p: { id_business: number }) => p.id_business === 1), "Adam's table 5 (same id) is not seen");
  // a page of 50, as the app reads (TABLE READ RULE): with no limit, the PC refuses more than 100 rows, and every run adds products.
  // Why: Riva reached 128 and this read was refused (PGRST100) on every run (2026-12-19)
  const products = await get("/rest/v1/product?select=id,menu:menu!product_menu_fkey(name)&order=id&limit=50", t, { prefer: "count=exact" });
  const n = Number((await admin.query("SELECT count(*) FROM public.product WHERE id_business = 1")).rows[0].count);
  assert.equal(products.headers.get("content-range"), `0-${Math.min(50, n) - 1}/${n}`, "the first 50 of Riva's products, and all of them counted");
  const first = (await admin.query("SELECT m.name FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu WHERE p.id_business = 1 ORDER BY p.id LIMIT 1")).rows[0].name;
  assert.deepEqual((await products.json())[0].menu.name, first, "the joined menu row, as the database holds it");
  const one = await get("/rest/v1/product?select=id&id=eq.1000", t, { accept: "application/vnd.pgrst.object+json" });
  assert.deepEqual(await one.json(), { id: 1000 });
  const none = await get("/rest/v1/product?select=id&id=eq.999999", t, { accept: "application/vnd.pgrst.object+json" });
  assert.equal(none.status, 406);
});

test("refused: no login, a forged or expired one, a password hash, a table write, an unknown table", { skip }, async () => {
  const t = await token();
  const now = Math.floor(Date.now() / 1000);
  const forged = await signJwt(claimsFor(2, 1000, now, "x"), "another-key".padEnd(48, "y"));
  const expired = await signJwt({ ...claimsFor(1, 1000, now - 13 * 3600, "x") }, KEY);
  for (const auth of [undefined, forged, expired, "garbage"]) {
    const r = await get("/rest/v1/place?select=id", auth);
    assert.equal(r.status, 401);
    assert.equal(JSON.parse((await r.json()).details).code, "LOGIN_AGAIN");
  }
  assert.equal((await (await get("/rest/v1/staff?select=*", t)).json()).code, "42501", "no login reads a password hash");
  assert.equal((await (await get("/rest/v1/staff?select=password_hash", t)).json()).code, "42501");
  assert.equal((await post("/rest/v1/place", { number: 9 }, t)).status, 405);
  assert.equal((await fetch(`${base}/rest/v1/place?id=eq.1000`, { method: "DELETE", headers: { authorization: `Bearer ${t}` } })).status, 405);
  assert.equal((await (await get("/rest/v1/pg_shadow?select=passwd", t)).json()).code, "PGRST205");
});

test("a token issued before the password changed is refused by the database (STAFF TOKEN RULE)", { skip }, async () => {
  const now = Math.floor(Date.now() / 1000);
  const old = await signJwt(claimsFor(1, 1000, now - 600, randomUUID()), KEY);
  await admin.query("UPDATE public.staff SET login_valid_from = now() - interval '60 seconds' WHERE id_business = 1 AND id = 1000");
  try {
    const r = await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: 1000, p_order_type: "on_site" }, old);
    assert.equal(JSON.parse((await r.json()).details).code, "LOGIN_AGAIN");
  } finally {
    await admin.query("UPDATE public.staff SET login_valid_from = NULL WHERE id_business = 1 AND id = 1000");
  }
});

// before, a password change was dated with the PC's own clock while logins carry the corrected time (clock.ts, point 5). Example: the
// PC's clock was a day ahead; Omar got a new password and every login of his was refused until the next day. A day behind: the
// phone that had his old password stayed logged in
test("the PC's clock is wrong: a password change is dated with the corrected time the logins carry (STAFF TOKEN RULE)", { skip }, async () => {
  const right = Math.floor(Date.now() / 1000) + 86_400;   // the real time is a day after this database's clock
  const pc = openDatabase(DB_URL!, () => right);
  const ownerId = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  const owner = claimsFor(1, ownerId, Math.floor(Date.now() / 1000), randomUUID());
  try {
    const name = `clock-${randomUUID().slice(0, 8)}`;
    const made = await pc.asLogin("authenticated", owner, async (q) =>
      (await q("SELECT public.add_staff($1, 'Secret#2026x') AS r", [name])).rows[0].r.id as number);
    await pc.asLogin("authenticated", owner, (q) => q("SELECT public.update_staff($1, $2, 'Secret#2027x', NULL, NULL)", [made, name]));
    const saved = (await admin.query("SELECT extract(epoch FROM login_valid_from)::bigint AS t FROM public.staff WHERE id_business = 1 AND id = $1", [made])).rows[0].t;
    assert.equal(Number(saved), right, "the corrected time, not the database's clock");
  } finally { await pc.close(); }
});

test("writes: a bill and an order are saved here, queued for the cloud, and a retry saves nothing twice", { skip }, async () => {
  const t = await token();
  const key = randomUUID();
  const open = { p_request_key: key, p_id_place: 1000, p_order_type: "on_site" };
  const first = await (await post("/rest/v1/rpc/open_bill", open, t)).json();
  assert.deepEqual(await (await post("/rest/v1/rpc/open_bill", open, t)).json(), first, "Try again with the same key: the same answer");
  // this bill's own lines: the other test file saves orders at the same time
  const lines = async () => Number((await admin.query("SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_reservation = $1",
    [first.id_reservation])).rows[0].count);
  const before = await lines();
  const queued = Number((await admin.query("SELECT count(*) FROM public.sync_queue WHERE id_business = 1")).rows[0].count);
  const send = { p_request_key: randomUUID(), p_id_reservation: first.id_reservation, p_lines: [{ id_product: 1000, quantity: 1 }] };
  assert.equal((await post("/rest/v1/rpc/send_order", send, t)).status, 200);
  assert.equal((await post("/rest/v1/rpc/send_order", send, t)).status, 200, "the retry");
  assert.equal(await lines(), before + 1);
  assert.ok(Number((await admin.query("SELECT count(*) FROM public.sync_queue WHERE id_business = 1")).rows[0].count) > queued, "queued for the cloud");
});

test("a failed call is written to the developer's error log, without the password (WHO LOGS A FAILED ACTION)", { skip }, async () => {
  const t = await token();
  const marker = `atk-${randomUUID().slice(0, 8)}`;
  // the waiter may not add staff: refused, undone, then logged with the waiter's business and id, the password left out
  const r = await post("/rest/v1/rpc/add_staff", { p_username: marker, p_password: "Secret#2026x" }, t);
  assert.equal(JSON.parse((await r.json()).details).code, "NO_PERMISSION");
  const row = (await admin.query(`SELECT id_business, id_staff, error_code, severity::text, error_details::text AS d
    FROM public.system_error_log WHERE error_details::text LIKE $1 ORDER BY id DESC LIMIT 1`, [`%${marker}%`])).rows[0];
  assert.deepEqual({ ...row, d: undefined }, { id_business: "1", id_staff: "1000", error_code: "NO_PERMISSION", severity: "info", d: undefined });
  assert.match(row.d, /"p_password": "\[left out\]"/);
  assert.doesNotMatch(row.d, /Secret#2026x/);
  assert.equal(Number((await admin.query("SELECT count(*) FROM public.staff WHERE username = $1", [marker])).rows[0].count), 0, "nothing saved");
});

test("refused calls: not open to staff logins, cloud only, another business's row, an extra input, not JSON", { skip }, async () => {
  const t = await token();
  const r1 = await post("/rest/v1/rpc/approve_online_order", {}, t);
  assert.equal(r1.status, 404);
  const r2 = await post("/rest/v1/rpc/register_business", {}, t);
  assert.equal(JSON.parse((await r2.json()).details).code, "CLOUD_ONLY");
  // Adam's open bill has the same kind of id; Riva's waiter sends to an id that is not in Riva's business
  const r3 = await post("/rest/v1/rpc/send_order", { p_request_key: randomUUID(), p_id_reservation: 987654, p_lines: [{ id_product: 1000, quantity: 1 }] }, t);
  assert.equal(JSON.parse((await r3.json()).details).code, "NOT_FOUND");
  const r4 = await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: 1000, p_order_type: "on_site", p_id_business: 2 }, t);
  assert.equal((await r4.json()).code, "PGRST202");
  const r5 = await fetch(`${base}/rest/v1/rpc/open_bill`, { method: "POST", headers: { authorization: `Bearer ${t}` }, body: "{not json" });
  assert.equal((await r5.json()).code, "PGRST102");
});

test("live: the staff app's own subscription hears a dish sent on another tablet; Adam's tablet hears nothing", { skip }, async () => {
  const t = await token();
  const adamToken = await signJwt(claimsFor(2, 1000, Math.floor(Date.now() / 1000), randomUUID()), KEY);
  // the same code the staff app runs (shared/services/supabase/bills.ts), pointed at the shop PC
  const heard = { riva: 0, adam: 0 };
  const watch = (who: "riva" | "adam", tok: string) => {
    const client = createClient(base, "shop-pc", { accessToken: async () => tok });
    // like the app, which subscribes on a screen well after its client loaded the login (the client then sends the login
    // with the join; subscribed in the same instant, it would join first and log in later, also handled: live.test.ts)
    return new Promise<() => void>((resolve) => setTimeout(resolve, 100)).then(() => new Promise<() => void>((resolve, reject) => {
      const channel = client.channel(`bills-${who}`)
        .on("postgres_changes", { event: "*", schema: "public", table: "reservation" }, () => { heard[who]++; })
        .on("postgres_changes", { event: "*", schema: "public", table: "reservation_order" }, () => { heard[who]++; })
        .subscribe((status) => {
          // stop: leave the channel and close the socket, or it keeps reconnecting and the test never ends
          if (status === "SUBSCRIBED") resolve(() => { void client.removeChannel(channel); client.realtime.disconnect(); });
          else if (status !== "CLOSED") reject(new Error(status));
        });
    }));
  };
  const stopRiva = await watch("riva", t), stopAdam = await watch("adam", adamToken);
  try {
    const open = await (await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: 1000, p_order_type: "on_site" }, t)).json();
    await post("/rest/v1/rpc/send_order", { p_request_key: randomUUID(), p_id_reservation: open.id_reservation, p_lines: [{ id_product: 1001, quantity: 1 }] }, t);
    for (let i = 0; i < 40 && heard.riva === 0; i++) await new Promise((r) => setTimeout(r, 50));
    assert.ok(heard.riva > 0, "Riva's screen hears the new dish");
    await new Promise((r) => setTimeout(r, 300));
    assert.equal(heard.adam, 0, "Adam's screen hears nothing of Riva's business");
  } finally { stopRiva(); stopAdam(); }
});

test("live: the database's wake-up names the business, table and change, never the row", { skip }, async () => {
  const c = new pg.Client({ connectionString: DB_URL });
  await c.connect();
  const got: string[] = [];
  c.on("notification", (n) => got.push(n.payload ?? ""));
  await c.query("LISTEN sync_queue");
  try {
    const t = await token();
    // a takeaway bill always opens a new bill, so something is written (table 5 may already have one open)
    const open = await (await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, t)).json();
    assert.ok(open.id_reservation, JSON.stringify(open));
    await new Promise((r) => setTimeout(r, 200));
    assert.ok(got.length > 0, "a wake-up was sent");
    for (const p of got) assert.deepEqual(Object.keys(JSON.parse(p)).sort(), ["id_business", "op", "table"], p);
  } finally { await c.end(); }
});

test("a joined list comes back whole up to 100 rows; with more the whole read is refused, never shortened", { skip }, async () => {
  const t = await token();
  const open = await (await post("/rest/v1/rpc/open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" }, t)).json();
  const send = async (n: number) => {
    const r = await post("/rest/v1/rpc/send_order", { p_request_key: randomUUID(), p_id_reservation: open.id_reservation,
      p_lines: Array.from({ length: n }, (_, i) => ({ id_product: 1001, quantity: 1, note: `plate ${i}` })) }, t);
    assert.equal(r.status, 200, await r.clone().text());
  };
  const ask = (select: string) => fetch(`${base}/rest/v1/reservation?select=${select}&id=eq.${open.id_reservation}`, { headers: { authorization: `Bearer ${t}` } });
  const lines = "id,lines:reservation_order!reservation_order_bill_fkey(id)";
  await send(50); await send(50);
  const whole = await ask(lines);
  assert.equal(whole.status, 200, await whole.clone().text());
  assert.equal((await whole.json())[0].lines.length, 100);
  await send(1);
  const more = await ask(lines);
  assert.equal(more.status, 400);
  assert.equal((await more.json()).code, "PGRST100");
  assert.equal((await ask("id")).status, 200, "the bill itself still opens");
});

test("a broken %-code in the address: refused with its own code, never \"Something went wrong\"", { skip }, async () => {
  const t = await token();
  for (const path of ["/rest/v1/place%E0%A4%A", "/rest/v1/rpc/open_bill%E0"]) {
    const r = await fetch(base + path, { method: path.includes("rpc") ? "POST" : "GET", headers: { authorization: `Bearer ${t}` } });
    assert.equal(r.status, 400, path);
    assert.equal((await r.json()).code, "PGRST100", path);
  }
  const s = await fetch(`${base}/storage/v1/object/sign/products/1/products/2/3.webp%E0?token=x`);
  assert.equal(s.status, 400);
  assert.equal((await s.json()).error, "InvalidKey");
});

test("emergency mode: a login through the plain door works only there and only while it is open; the door takes no other", { skip }, async () => {
  let open = true;
  const catalog = await readCatalog(db.catalog);
  const door = createServer(createHandler({ db, catalog, key: KEY, identity: () => ({ slug: "riva", type: "restaurant", ready: true }), appDir: "/nonexistent",
    door: { open: () => open } }));
  await new Promise<void>((r) => door.listen(0, "127.0.0.1", r));
  const doorBase = `http://127.0.0.1:${(door.address() as { port: number }).port}`;
  const doorLogin = await (await fetch(`${doorBase}/functions/v1/staff-login`, { method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ slug: "riva", username: "waiter", password: "Waiter#2026" }) })).json();
  const claims = JSON.parse(Buffer.from(String(doorLogin.token).split(".")[1], "base64url").toString());
  assert.equal(claims.door, "emergency", "the door's own login");
  const read = (b: string, t: string) => fetch(`${b}/rest/v1/place?select=id&limit=1`, { headers: { authorization: `Bearer ${t}` } });
  assert.equal((await read(doorBase, doorLogin.token)).status, 200, "it works through the door");
  assert.equal((await read(base, doorLogin.token)).status, 401, "never on the normal address");
  assert.equal((await read(doorBase, await token())).status, 401, "the door takes no normal login");
  open = false;
  assert.equal((await read(doorBase, doorLogin.token)).status, 401, "the door shut: its logins end");
  door.close();
});

// before, the pool stopped listening to a connection while a request used it: PostgreSQL restarting in the middle of an
// order (its fixes, a crash) ended the whole program, and every tablet showed "server offline"
test("the database connection is cut in the middle of a request: that request fails, the program and the next one go on", { skip }, async () => {
  const own = openDatabase(DB_URL!);   // its own, so a connection lost unheard fails this test and no other
  const cut = own.asLogin("authenticated", {}, async (q) => {
    const pid = (await q("SELECT pg_catalog.pg_backend_pid() AS pid")).rows[0].pid;
    const running = q("SELECT pg_catalog.pg_sleep(5)");
    await Promise.all([running, admin.query("SELECT pg_catalog.pg_terminate_backend($1)", [pid])]);
  });
  await assert.rejects(cut, (e: Error) => e instanceof DatabaseAway && /terminat/i.test(e.message), "the request fails as usual, as a database that went away");
  await assert.rejects(own.asLogin("authenticated", {}, (q) => q("SELECT 1 / 0")), (e: { code?: string }) => e.code === "22012", "the database's own refusal stays what it is");
  await new Promise((r) => setTimeout(r, 200));   // the lost connection's own 'error' event comes a moment later
  const next = await own.asLogin("authenticated", {}, async (q) => (await q("SELECT 1 AS ok")).rows[0].ok);
  assert.equal(next, 1, "the next request gets a fresh connection");
  await own.close();
});

// cloud mode: the PC's own staff table is empty, so a PC that asked it refused the real owner ("only the owner …"). The cloud
// here is the server above: it answers the staff table as Supabase does, with the same rows and read policies.
test("cloud mode: the cloud says who the owner is, for Update now and the network card; anything else changes nothing", { skip }, async (t) => {
  const PC_KEY = "this-pcs-own-key-".padEnd(48, "y");
  const done: string[] = [];
  let broken: [number, string] = [200, "null"];   // what the broken cloud answers
  const brokenCloud = createServer((_q, r) => r.writeHead(broken[0]).end(broken[1]));
  await new Promise<void>((r) => brokenCloud.listen(0, "127.0.0.1", r));
  t.after(() => { brokenCloud.closeAllConnections(); brokenCloud.close(); });
  /** Update now and the network card, from a tablet, on a PC whose cloud is at `url`. */
  const both = async (url: string, login: string) => {
    const handle = createHandler({ key: PC_KEY, appDir: "/nonexistent", catalog: {} as never,
      db: { asLogin: async (_r: string, _c: object, run: (q: () => Promise<{ rows: [] }>) => unknown) => run(async () => ({ rows: [] })) } as never,   // no staff here
      identity: () => ({ slug: "riva", type: "restaurant", ready: true, mode: "cloud" }),
      cloud: { url, key: "sb_publishable_x", verify: (token, n) => verifyJwt(token, KEY, n) },
      updates: { status: () => ({}) as never, updateNow: () => !!done.push("update") },
      network: { status: () => ({}) as never, choose: (card) => !!done.push(card) }, setup: { status: () => ({ stage: "ready" }) } as never });
    const pc = createServer((q, r) => {
      Object.defineProperty(q.socket, "remoteAddress", { value: "192.168.1.50", configurable: true });   // on this computer itself the card needs no login
      void handle(q, r);
    });
    await new Promise<void>((r) => pc.listen(0, "127.0.0.1", r));
    const answers = [];
    for (const [path, body] of [["update-now", {}], ["network", { card: "Wi-Fi" }]] as const) {
      const r = await fetch(`http://127.0.0.1:${(pc.address() as { port: number }).port}/setup/v1/${path}`, { method: "POST",
        headers: { authorization: `Bearer ${login}`, "content-type": "application/json" }, body: JSON.stringify(body) });
      answers.push(r.status === 200 ? "done" : `${r.status} ${(await r.json()).code}`);
    }
    pc.closeAllConnections(); pc.close();
    return answers;
  };
  const at = Math.floor(Date.now() / 1000);
  const idOwner = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  const owner = await signJwt(claimsFor(1, idOwner, at, randomUUID()), KEY), waiter = await token();
  const twice = (answer: string) => [answer, answer];

  assert.deepEqual(await both(base, owner), twice("done"), "the owner");
  assert.deepEqual(done.splice(0), ["update", "Wi-Fi"]);
  assert.deepEqual(await both(base, waiter), twice("403 OWNER_ONLY"), "a waiter");
  assert.deepEqual(await both(base, await signJwt(claimsFor(1, idOwner, at, randomUUID()), PC_KEY)), twice("401 LOGIN_AGAIN"),
    "a login this PC signed before the business moved back to the cloud");
  assert.deepEqual(await both("http://127.0.0.1:9", owner), twice("502 CLOUD_UNREACHABLE"), "no internet");
  const brokenUrl = `http://127.0.0.1:${(brokenCloud.address() as { port: number }).port}`;
  for (const [status, body, answer] of [[200, "null", "502 CLOUD_UNREACHABLE"], [200, "<html>log in to the Wi-Fi</html>", "502 CLOUD_UNREACHABLE"],
    [503, "", "502 CLOUD_UNREACHABLE"], [200, "[]", "403 OWNER_ONLY"], [200, "[null]", "403 OWNER_ONLY"], [200, '[{"is_admin":"true"}]', "403 OWNER_ONLY"]] as const) {
    broken = [status, body];
    assert.deepEqual(await both(brokenUrl, owner), twice(answer), `the cloud answers ${status} ${body}`);
  }
  assert.deepEqual(done, [], "nothing was updated or chosen");
});

/** Another shop PC on the same database, as `deps` sets it up, reached as a tablet on the Wi-Fi reaches it. */
async function anotherPc(deps: Partial<Parameters<typeof createHandler>[0]>) {
  const handle = createHandler({ db, catalog: await readCatalog(db.catalog), key: KEY, appDir: "/nonexistent",
    identity: () => ({ slug: "riva", type: "restaurant", ready: true }), ...deps });
  const pc = createServer((q, r) => {
    Object.defineProperty(q.socket, "remoteAddress", { value: "192.168.1.50", configurable: true });
    void handle(q, r);
  });
  await new Promise<void>((r) => pc.listen(0, "127.0.0.1", r));
  return { url: `http://127.0.0.1:${(pc.address() as { port: number }).port}`, close: () => { pc.closeAllConnections(); pc.close(); } };
}

// before, a status check that ran out of time on a busy database answered "log in again", and the app signs out on that. Example: on a
// Friday night a report kept the database busy, and Omar's tablet went to the login page in the middle of an order
test("the status on a busy database: never \"log in again\", and answered within its 3 seconds", { skip }, async (t) => {
  const pc = await anotherPc({ setup: { status: () => ({ stage: "ready", slug: "riva", asked_by: "waiter", problem: null }) } as never });
  const busy = new pg.Client({ connectionString: ADMIN_URL });
  await busy.connect();
  t.after(async () => { await busy.query("ROLLBACK").catch(() => undefined); await busy.end(); pc.close(); });
  const waiter = await token();
  const ask = () => fetch(`${pc.url}/setup/v1/status`, { headers: { host: "riva.local.fasolya.com", authorization: `Bearer ${waiter}` } });
  assert.equal((await ask()).status, 200, "a quiet database: the status");
  // the staff table held by another transaction, as a long report or a migration can: the check waits until its time ends
  await busy.query("BEGIN");
  // the lock gives up after half a second and tries again: a lock still waiting for it holds every other login of the shared
  // dev database behind it. Why: while another file's long transaction was open, every test's request waited behind this one
  // and ran out of its 10 s (57014, 2026-12-19); once the whole run hung for 20 minutes
  await busy.query("SET LOCAL lock_timeout = '500ms'");
  for (let tries = 1; ; tries++) {
    await busy.query("SAVEPOINT take");
    try { await busy.query("LOCK TABLE public.staff IN ACCESS EXCLUSIVE MODE"); break; } catch (e) {
      await busy.query("ROLLBACK TO SAVEPOINT take");
      if (tries === 60) throw e;
      await new Promise((r) => setTimeout(r, 250));
    }
  }
  const started = Date.now(), r = await ask(), body = await r.json() as { code?: string; asked_by?: unknown };
  assert.deepEqual([r.status, body.code, body.asked_by], [500, "DATABASE_BUSY", undefined], "nothing of the status, the tablet stays logged in, and it says busy, not down");
  assert.ok(Date.now() - started < 6000, `answered after ${Date.now() - started} ms, not the 10 s of a normal call`);
  await busy.query("ROLLBACK");
  assert.equal((await ask()).status, 200, "free again: the status");
});

// before, a request waited for a connection with no limit: all of them at work, it said nothing until one was free; a database whose
// packets a firewall dropped, the tablet spun up to 2 minutes. Now: busy, or away, within the wait (CLEAR ERRORS: each its own code)
test("every connection at work: the next request is told DATABASE_BUSY within its wait, and runs once one is free", { skip }, async () => {
  const small = openDatabase(DB_URL!, undefined, 300);
  let free!: () => void;
  const held = new Promise<void>((r) => { free = r; });
  const working = Array.from({ length: 8 }, () => small.asLogin("fasolya_local_server", {}, () => held));
  await new Promise((r) => setTimeout(r, 300));   // all 8 connected and at work
  const started = Date.now();
  await assert.rejects(small.asLogin("fasolya_local_server", {}, (q) => q("SELECT 1")),
    (e: Error) => e instanceof DatabaseAway && (e as DatabaseAway).code === "DATABASE_BUSY", "busy, not down");
  assert.ok(Date.now() - started < 2000, `told after ${Date.now() - started} ms`);
  free();
  await Promise.all(working);
  assert.equal((await small.asLogin("fasolya_local_server", {}, (q) => q("SELECT 1 AS n"))).rows[0].n, 1, "one free again: it runs");
  await small.close();
});

// before, these were one line in a file on the shop's computer: waiters saw "Something went wrong" all evening and the developer
// heard nothing (NOTHING STOPS THE PROGRAM)
test("a request that fails in a way nobody foresaw: in the developer's error log, once; what the request itself did wrong is not", { skip }, async (t) => {
  reportTo(async (what, e, at) => { await logProgramError(db, 1, what, e, at); return true; });
  t.after(() => reportTo(null));
  const said = t.mock.method(console, "error", () => undefined);
  const mark = `atk-${randomUUID().slice(0, 8)}`, tok = await token();
  let broken = false;
  // the real database, whose disk cannot be read once `broken`: PostgreSQL's own failure for it
  const damaged: Database = { ...db, asLogin: (role, claims, run) => db.asLogin(role, claims, async (q) => {
    if (broken && role === "authenticated") await q(`DO $$ BEGIN RAISE EXCEPTION 'could not read block: ${mark} read' USING ERRCODE = 'XX001'; END $$`);
    return run(q);
  }) };
  const pc = await anotherPc({ db: damaged, printers: { found: async () => { throw Object.assign(new Error(`EPIPE: ${mark} \0 found`), { code: "EPIPE" }); }, send: async () => undefined } });
  const ask = (path: string, body?: unknown) => fetch(pc.url + path, { method: body ? "POST" : "GET",
    headers: { authorization: `Bearer ${tok}`, "content-type": "application/json" }, body: body ? JSON.stringify(body) : undefined });
  const start = Number((await admin.query("SELECT coalesce(max(id), 0) AS n FROM public.system_error_log WHERE id_business = 1")).rows[0].n);
  const rows = async (n: number) => {
    for (let i = 0; ; i++) {
      const r = (await admin.query("SELECT error_code AS c, severity::text AS s, error_message AS m, error_details ->> 'reason' AS d FROM public.system_error_log WHERE id_business = 1 AND id > $1 ORDER BY id", [start])).rows;
      if (r.length >= n || i > 40) return r;
      await new Promise((x) => setTimeout(x, 25));
    }
  };
  for (let i = 0; i < 3; i++) {
    const r = await ask("/printers/v1/found");
    assert.deepEqual([r.status, (await r.json()).code], [500, "UNKNOWN"], "a file's or network's own code is never shown as a database answer");
  }
  broken = true;
  assert.equal((await ask("/rest/v1/place?select=id")).status, 400);
  broken = false;
  const net = { c: "PROGRAM_ERROR", s: "critical", m: "a request failed on the shop PC; the program went on" };
  const both = [{ ...net, d: `EPIPE: ${mark}  found` }, { ...net, d: `could not read block: ${mark} read` }];
  assert.deepEqual(await rows(2), both, "each cause once, not once per tap");

  // the request's own mistakes, and a refused call that is in the log already, are not told by the net
  assert.equal((await ask("/rest/v1/place?select=id&id=eq.abc")).status, 400);
  assert.equal((await ask("/rest/v1/nothing?select=id")).status, 404);
  assert.equal((await ask("/rest/v1/rpc/add_staff", { p_username: mark, p_password: "Secret#2026x" })).status, 400);
  // a tablet whose Wi-Fi drops while it sends
  await new Promise<void>((done) => {
    const s = connect(Number(new URL(pc.url).port), "127.0.0.1", () => {
      s.write(`POST /rest/v1/rpc/open_bill HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer ${tok}\r\nContent-Length: 500\r\n\r\n{`);
      setTimeout(() => s.destroy(), 100);
    }).on("close", () => setTimeout(done, 150));
  });
  assert.deepEqual((await rows(3)).map((r) => r.c), ["PROGRAM_ERROR", "PROGRAM_ERROR", "NO_PERMISSION"], "nothing more");
  assert.equal(said.mock.callCount(), 0, "nothing in this PC's text log");
  pc.close();
});

test("the database does not answer: the tablet is told exactly that, and the next try works once it does", { skip }, async (t) => {
  const told: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${(e as { code?: string }).code}`); return true; });
  t.after(() => reportTo(null));
  const gone = openDatabase("postgres://nobody@127.0.0.1:1/none"), tok = await token();
  let away = true;
  const pc = await anotherPc({ db: { ...db, asLogin: (role, claims, run) => (away ? gone : db).asLogin(role, claims, run) } });
  const headers = { authorization: `Bearer ${tok}`, "content-type": "application/json" };
  const login = () => fetch(`${pc.url}/functions/v1/staff-login`, { method: "POST", headers, body: JSON.stringify({ slug: "riva", username: "waiter", password: "Waiter#2026" }) });
  const read = () => fetch(`${pc.url}/rest/v1/place?select=id`, { headers });
  const call = () => fetch(`${pc.url}/rest/v1/rpc/add_staff`, { method: "POST", headers, body: "{\"p_username\":\"x\",\"p_password\":\"Secret#2026x\"}" });
  for (const ask of [read, call, login]) {
    const r = await ask(), body = await r.json();
    assert.deepEqual([r.status, body.code, toDbError(body).code], [500, "DATABASE_AWAY", "DATABASE_AWAY"], ask.name);
  }
  assert.deepEqual(told, ["a request: DATABASE_AWAY"], "the developer hears it once");
  away = false;
  assert.deepEqual([(await read()).status, (await login()).status], [200, 200]);
  pc.close(); await gone.close();
});

test("a debt on a customer with the app: the PC reads what the customer answered on the cloud; not confirmed or no internet saves nothing", { skip }, async (t) => {
  const sara = randomUUID(), saraName = `Sara ${sara.slice(0, 8)}`, saraPhone = `077${String(Date.now()).slice(-8)}`, reqId = Date.now() % 1e9, asked: number[] = [];
  let cloud: () => Promise<unknown> = async () => [];
  // the cloud's answers stand in for the cloud (no customer's phone can answer a test), the bills and debts are this PC's own
  const pc = await anotherPc({ debts: { relay: async () => { throw new Error("not asked here"); }, read: (idBill: number) => { asked.push(idBill); return cloud(); } } as never });
  t.after(pc.close);
  const owner = await signJwt(claimsFor(1, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id),
    Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const rpc = (fn: string, body: object) => fetch(`${pc.url}/rest/v1/rpc/${fn}`, { method: "POST", body: JSON.stringify(body),
    headers: { authorization: `Bearer ${owner}`, "content-type": "application/json" } });
  const code = async (r: Response) => r.status === 200 ? "saved" : JSON.parse((await r.json()).details).code as string;
  const bill = async () => {
    const id = (await (await rpc("open_bill", { p_request_key: randomUUID(), p_id_place: null, p_order_type: "takeaway" })).json()).id_reservation as number;
    assert.equal((await rpc("send_order", { p_request_key: randomUUID(), p_id_reservation: id, p_lines: [{ id_product: 1001, quantity: 1 }] })).status, 200);
    return id;
  };
  const debts = async (id: number) => (await admin.query("SELECT id_debt_request FROM public.reservation_transaction WHERE id_business = 1 AND id_reservation = $1 AND type = 'debt'", [id])).rows;
  const b = await bill();
  const owed = Number((await admin.query("SELECT final_total - paid AS left FROM public.reservation WHERE id_business = 1 AND id = $1", [b])).rows[0].left);
  const request = (status: string, amount = owed) => ({ id: reqId, status, id_customer: sara, amount,
    ...(status === "confirmed" ? { name: saraName, phone: saraPhone } : {}) });
  const close = { p_request_key: randomUUID(), p_id_reservation: b, p_settle_way: "debt", p_id_debt_request: reqId };

  cloud = async () => { throw new Error("the internet is down"); };
  assert.equal(await code(await rpc("close_bill", close)), "DEBT_NEEDS_INTERNET");
  for (const odd of [null, "x", { requests: [] }]) { cloud = async () => odd; assert.equal(await code(await rpc("close_bill", close)), "DEBT_NEEDS_INTERNET", "not the cloud's answer"); }
  cloud = async () => [request("pending")];
  assert.equal(await code(await rpc("close_bill", close)), "DEBT_NOT_CONFIRMED", "Sara has not answered yet");
  cloud = async () => [request("confirmed", owed - 1)];
  assert.equal(await code(await rpc("close_bill", close)), "DEBT_AMOUNT_CHANGED", "she confirmed another amount");
  assert.deepEqual(await debts(b), [], "nothing saved");
  const logged = (await admin.query("SELECT error_code FROM public.system_error_log WHERE id_business = 1 AND error_details::text LIKE $1", [`%${close.p_request_key}%`])).rows.map((r) => r.error_code);
  assert.deepEqual(logged.sort(), ["DEBT_AMOUNT_CHANGED", "DEBT_NEEDS_INTERNET", "DEBT_NEEDS_INTERNET", "DEBT_NEEDS_INTERNET", "DEBT_NEEDS_INTERNET", "DEBT_NOT_CONFIRMED"],
    "each refusal logged once, never the question in between");
  cloud = async () => [request("confirmed")];
  assert.equal(await code(await rpc("close_bill", close)), "saved", "she confirmed it");
  assert.deepEqual([...new Set(asked)], [b], "only this bill was asked about");
  assert.deepEqual((await debts(b)).map((r) => Number(r.id_debt_request)), [reqId], "the debt names her request");
  assert.deepEqual((await admin.query("SELECT name, phone_number FROM public.business_customer WHERE id_business = 1 AND id_customer = $1", [sara])).rows,
    [{ name: saraName, phone_number: saraPhone }], "she is the business's customer now, with the phone she shared");
  // "Try again" after a lost reply, with the internet gone meanwhile: the saved answer, and no question
  cloud = async () => { throw new Error("the internet is down"); };
  const before = asked.length;
  assert.equal(await code(await rpc("close_bill", close)), "saved");
  assert.equal((await debts(b)).length, 1, "not saved twice");
  // picking her by hand from the customers: refused before the cloud is asked
  const sarasRow = Number((await admin.query("SELECT id FROM public.business_customer WHERE id_business = 1 AND id_customer = $1", [sara])).rows[0].id);
  assert.equal(await code(await rpc("close_bill", { p_request_key: randomUUID(), p_id_reservation: await bill(), p_settle_way: "debt", p_id_business_customer: sarasRow })),
    "DEBT_NEEDS_CONFIRMATION");
  // a customer without the app, no internet: as always
  const plain = (await (await rpc("find_or_create_business_customer", { p_name: `No app ${randomUUID().slice(0, 8)}` })).json()).id as number;
  assert.equal(await code(await rpc("close_bill", { p_request_key: randomUUID(), p_id_reservation: await bill(), p_settle_way: "debt", p_id_business_customer: plain })), "saved");
  assert.equal(asked.length, before, "the cloud is not asked about them");
});

test("a hybrid tablet's debt requests: passed on for the staff member this PC checked; garbage and the wrong login reach no cloud", { skip }, async (t) => {
  const sent: [string, unknown][] = [];
  // the cloud stands in for itself (its own side is tested in sql_test/attack/63_debt_requests.sql); the login check is this PC's
  const cloud = { businessId: () => 1, rpc: async (fn: string, body: unknown) => { sent.push([fn, body]); return { asked: fn }; } } as never;
  const pc = await anotherPc({ debts: createDebtRelay({ db, cloud }) });
  t.after(pc.close);
  const idOwner = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  const owner = await signJwt(claimsFor(1, idOwner, Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const call = (fn: string, body: unknown, tok = owner) => fetch(`${pc.url}/rest/v1/rpc/${fn}`, { method: "POST",
    body: typeof body === "string" ? body : JSON.stringify(body), headers: { authorization: `Bearer ${tok}`, "content-type": "application/json" } });
  const answer = async (r: Response) => r.status === 200 ? await r.json() : `${r.status} ${(await r.json()).code}`;

  assert.deepEqual(await answer(await call("list_bill_debts", { p_id_reservation: 5 })), { asked: "list_bill_debts_server" });
  assert.deepEqual(await answer(await call("ask_debt", { p_id_join_table: 3, p_amount: 1500 })), { asked: "ask_debt_server" });
  assert.deepEqual(await answer(await call("remove_debt_request", { p_id_debt_request: 9 })), { asked: "remove_debt_request_server" });
  assert.deepEqual(sent, [["list_bill_debts_server", { p_id_reservation: 5 }], ["ask_debt_server", { p_id_staff: idOwner, p_id_join_table: 3, p_amount: 1500 }],
    ["remove_debt_request_server", { p_id_debt_request: 9 }]], "for the staff member of the login, never one the tablet names");
  sent.length = 0;
  // the amount is money, not an id: 42.50 dollars goes on as it was typed, and 0, below 0 or too big get the cloud's own
  // answer (INVALID_VALUE, NEGATIVE_VALUE: fn_ask_debt), the one a cloud tablet gets (2026-12-07: whole numbers only here)
  for (const amount of [42.5, 0.01, 0, -5, 1e300])
    assert.deepEqual(await answer(await call("ask_debt", { p_id_join_table: 3, p_amount: amount })), { asked: "ask_debt_server" }, `amount ${amount}`);
  assert.deepEqual(sent.map(([, b]) => (b as { p_amount: number }).p_amount), [42.5, 0.01, 0, -5, 1e300], "each amount reaches the cloud unchanged");
  sent.length = 0;
  // NOTHING STOPS THE PROGRAM: what no app sends is refused here, the cloud is never asked, and a real call is still answered
  for (const [fn, body, want] of [["ask_debt", "{", "400 PGRST102"], ["ask_debt", "[]", "400 PGRST102"], ["ask_debt", "null", "400 PGRST102"],
    ["ask_debt", { p_id_join_table: "3", p_amount: 1500 }, "400 INVALID_VALUE"], ["ask_debt", { p_id_join_table: 3.5, p_amount: 1500 }, "400 INVALID_VALUE"],
    ["ask_debt", { p_id_join_table: 3 }, "400 INVALID_VALUE"], ["ask_debt", { p_id_join_table: 3, p_amount: "42.5" }, "400 INVALID_VALUE"],
    ["ask_debt", { p_id_join_table: 3, p_amount: null }, "400 INVALID_VALUE"], ["ask_debt", { p_id_join_table: 3, p_amount: [1] }, "400 INVALID_VALUE"],
    ["ask_debt", { p_id_join_table: 3, p_amount: 1500, p_id_staff: 1 }, "404 PGRST202"], ["list_bill_debts", { p_id_reservation: { a: 1 } }, "400 INVALID_VALUE"],
    ["remove_debt_request", {}, "400 INVALID_VALUE"], ["remove_debt_request", "x".repeat(5000), "400 PGRST102"]] as [string, unknown, string][])
    assert.equal(await answer(await call(fn, body)), want, `${fn} ${JSON.stringify(body).slice(0, 40)}`);
  // Adam's login on Riva's PC, and a new staff member of Riva who may not take payments
  const adam = await signJwt(claimsFor(2, 1000, Math.floor(Date.now() / 1000), randomUUID()), KEY);
  assert.equal(await answer(await call("list_bill_debts", { p_id_reservation: 5 }, adam)), "403 NO_PERMISSION");
  const name = `cook${randomUUID().slice(0, 6)}`;
  assert.equal((await call("add_staff", { p_username: name, p_password: "Cook#2026x" })).status, 200);
  const cook = (await (await loginAs(name, "Cook#2026x")).json()).token as string;
  assert.equal(await answer(await call("ask_debt", { p_id_join_table: 3, p_amount: 1500 }, cook)), "403 NO_PERMISSION");
  assert.deepEqual(sent, [], "the cloud was never asked");
  assert.deepEqual(await answer(await call("list_bill_debts", { p_id_reservation: 5 })), { asked: "list_bill_debts_server" }, "a real tablet is still answered");
});

test("a hybrid tablet's online payments on no bill (0303, 0340): listed for corrections staff; Given back lowers this PC's drawer once, saved only when the cloud marked it", { skip }, async (t) => {
  // the cloud stands in for itself (its own side is tested in sql_test/attack/97_late_online_payments.sql: it answers the payment's
  // details, the same answer for the same key, PAYMENT_ALREADY_GIVEN_BACK for another key); the login check, the drawer and the
  // Log are this PC's. Payment ids are new each run: the dev database keeps earlier runs' rows
  const cur = Number((await admin.query("SELECT id FROM public.currency WHERE id_business = 1 AND is_base")).rows[0].id);
  const idCash = 900_000_000 + Math.floor(Math.random() * 90_000_000), idApp = idCash + 1, idBig = idCash + 2, idLost = idCash + 3, idRace = idCash + 4;
  let late = [{ id: idCash, amount: 500, id_currency: cur, provider: "zaincash" }, { id: idApp, amount: 700, id_currency: cur, provider: "qicard" },
    { id: idBig, amount: 1e12, id_currency: cur, provider: "fastpay" }, { id: idLost, amount: 300, id_currency: cur, provider: "zaincash" },
    { id: idRace, amount: 300, id_currency: cur, provider: "zaincash" }];
  let whileAsked: (() => Promise<void>) | undefined;   // what another tablet does while the cloud is being asked
  const sent: [string, unknown][] = [];
  const answered = new Map<string, unknown>();
  let reachable = true, loseAnswer = false;
  const cloud = { businessId: () => 1, rpc: async (fn: string, body: { p_request_key?: string; p_id_online_payment?: number }) => {
    sent.push([fn, body]);
    if (fn === "list_late_online_payments_server") return late;
    if (!reachable) throw new CloudError("CLOUD_UNREACHABLE", 502);
    await whileAsked?.();
    let a = answered.get(body.p_request_key!);
    if (!a) {
      const p = late.find((x) => x.id === body.p_id_online_payment);
      if (!p) throw new CloudError("PAYMENT_ALREADY_GIVEN_BACK", 400);
      late = late.filter((x) => x !== p);
      a = p; answered.set(body.p_request_key!, a);
    }
    if (loseAnswer) { loseAnswer = false; throw new CloudError("CLOUD_UNREACHABLE", 502); }   // marked on the cloud, its answer lost
    return a;
  } } as never;
  const pc = await anotherPc({ latePayments: createLatePaymentRelay({ db, cloud }) });
  t.after(pc.close);
  const idOwner = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  const owner = await signJwt(claimsFor(1, idOwner, Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const call = (fn: string, body: unknown, tok = owner) => fetch(`${pc.url}/rest/v1/rpc/${fn}`, { method: "POST",
    body: typeof body === "string" ? body : JSON.stringify(body), headers: { authorization: `Bearer ${tok}`, "content-type": "application/json" } });
  const answer = async (r: Response) => {
    const j = await r.json();
    if (r.status === 200) return j;
    let c = j.code;
    try { c = JSON.parse(j.details).code ?? c; } catch { /* its own code */ }
    return `${r.status} ${c}`;
  };
  const drawer = async () => Number((await admin.query("SELECT balance FROM public.business_summary WHERE id_business = 1 AND id_currency = $1", [cur])).rows[0].balance);
  const logs = async (id: number) => (await admin.query("SELECT id_staff, details ->> 'from_drawer' AS d FROM public.log WHERE id_business = 1 AND table_name = 'customer_online_payment' AND record_id = $1", [id])).rows;
  assert.equal((await call("record_add_take_money", { p_request_key: randomUUID(), p_amount: 1000, p_id_currency: cur })).status, 200, "1,000 into the drawer");
  const d0 = await drawer();

  assert.deepEqual(await answer(await call("list_late_online_payments", {})), late, "the cloud's list, asked with this PC's login");
  // audit #8: "through the app" tapped by mistake while the cloud cannot be reached: nothing is kept here, so the cashier's next
  // tap "in cash" (same key: the tablet keeps it after a failure) is the one recorded, and the drawer goes down once
  const k1 = randomUUID();
  reachable = false;
  assert.equal(await answer(await call("give_back_online_payment", { p_request_key: k1, p_id_online_payment: idCash, p_from_drawer: false })), "502 CLOUD_UNREACHABLE");
  assert.equal(await drawer(), d0, "the cloud failed: the drawer did not move");
  assert.deepEqual(await logs(idCash), [], "and nothing was written here");
  reachable = true;
  assert.deepEqual(await answer(await call("give_back_online_payment", { p_request_key: k1, p_id_online_payment: idCash, p_from_drawer: true })), { id: idCash });
  assert.equal(await drawer(), d0 - 500, "in cash, the cashier's second choice: the drawer shows 500 less");
  assert.deepEqual(await logs(idCash), [{ id_staff: String(idOwner), d: "true" }], "one Log row, naming who gave it back, in cash");
  assert.deepEqual(sent.at(-1), ["give_back_online_payment_server", { p_request_key: k1, p_id_online_payment: idCash }], "the cloud gets the tablet's key");
  // through Qi Card's own app: nothing leaves the drawer
  assert.deepEqual(await answer(await call("give_back_online_payment", { p_request_key: randomUUID(), p_id_online_payment: idApp, p_from_drawer: false })), { id: idApp });
  assert.equal(await drawer(), d0 - 500, "the drawer did not move");
  assert.deepEqual(await logs(idApp), [{ id_staff: String(idOwner), d: "false" }]);
  // marked on the cloud, its answer lost: nothing here yet; the next tap gets the cloud's first answer and records it once
  const k2 = randomUUID();
  loseAnswer = true;
  assert.equal(await answer(await call("give_back_online_payment", { p_request_key: k2, p_id_online_payment: idLost, p_from_drawer: true })), "502 CLOUD_UNREACHABLE");
  assert.equal(await drawer(), d0 - 500, "the answer was lost: nothing recorded here yet");
  assert.deepEqual(await answer(await call("give_back_online_payment", { p_request_key: k2, p_id_online_payment: idLost, p_from_drawer: true })), { id: idLost });
  assert.equal(await drawer(), d0 - 800, "recorded on the next tap, though no longer listed");
  assert.deepEqual(await answer(await call("give_back_online_payment", { p_request_key: k2, p_id_online_payment: idLost, p_from_drawer: true })), { id: idLost });
  assert.equal(await drawer(), d0 - 800, "tried again: the drawer lowered once");
  assert.deepEqual(await logs(idLost), [{ id_staff: String(idOwner), d: "true" }]);
  // more cash than the drawer holds: refused here, the cloud never marks it
  sent.length = 0;
  assert.equal(await answer(await call("give_back_online_payment", { p_request_key: randomUUID(), p_id_online_payment: idBig, p_from_drawer: true })), "400 INSUFFICIENT_FUNDS");
  assert.deepEqual(sent.map(([fn]) => fn), ["list_late_online_payments_server"], "only the list was read");
  assert.deepEqual(await logs(idBig), [], "nothing written");
  // another tablet's tap on one already given back: the cloud refuses it, nothing here
  assert.equal(await answer(await call("give_back_online_payment", { p_request_key: randomUUID(), p_id_online_payment: idCash, p_from_drawer: true })), "400 PAYMENT_ALREADY_GIVEN_BACK");
  assert.equal(await drawer(), d0 - 800, "nothing taken from the drawer for it");
  // owner, 2026-12-19: the recording is held, not saved, while the cloud is asked, so another tablet's cash take-out in that moment
  // waits and is answered by what the drawer really holds. Before: the take-out went through between the try and the recording,
  // the cloud said "given back", this PC's recording was refused, and the payment was in no list with nothing recorded
  assert.equal((await call("record_add_take_money", { p_request_key: randomUUID(), p_amount: 1000, p_id_currency: cur })).status, 200, "1,000 more into the drawer");
  const d1 = await drawer();
  let other: Promise<Response> | undefined;
  whileAsked = async () => {
    other = call("record_add_take_money", { p_request_key: randomUUID(), p_amount: -(d1 - 100), p_id_currency: cur });
    await new Promise((r) => setTimeout(r, 500));   // time to reach the database, where it waits for the give-back
  };
  assert.deepEqual(await answer(await call("give_back_online_payment", { p_request_key: randomUUID(), p_id_online_payment: idRace, p_from_drawer: true })), { id: idRace });
  whileAsked = undefined;
  assert.equal(await answer(await other!), "400 INSUFFICIENT_FUNDS", "the other tablet's take-out waited, then found 300 less in the drawer");
  assert.equal(await drawer(), d1 - 300, "the drawer shows the 300 given back, and nothing else");
  assert.deepEqual(await logs(idRace), [{ id_staff: String(idOwner), d: "true" }], "recorded once, by who gave it back");
  // NOTHING STOPS THE PROGRAM: what no app sends is refused here, the cloud is never asked, and a real call is still answered
  sent.length = 0;
  const ok = { p_request_key: randomUUID(), p_id_online_payment: idBig, p_from_drawer: false };
  for (const [fn, body, want] of [["give_back_online_payment", "{", "400 PGRST102"], ["give_back_online_payment", "[]", "400 PGRST102"],
    ["give_back_online_payment", "null", "400 PGRST102"], ["give_back_online_payment", { ...ok, p_request_key: "x" }, "400 INVALID_VALUE"],
    ["give_back_online_payment", { ...ok, p_id_online_payment: "5" }, "400 INVALID_VALUE"], ["give_back_online_payment", { ...ok, p_id_online_payment: 5.5 }, "400 INVALID_VALUE"],
    ["give_back_online_payment", { ...ok, p_from_drawer: "yes" }, "400 INVALID_VALUE"], ["give_back_online_payment", { p_request_key: ok.p_request_key }, "400 INVALID_VALUE"],
    ["give_back_online_payment", { ...ok, p_id_staff: 1 }, "404 PGRST202"], ["list_late_online_payments", { p_id_business: 2 }, "404 PGRST202"],
    ["give_back_online_payment", "x".repeat(5000), "400 PGRST102"]] as [string, unknown, string][])
    assert.equal(await answer(await call(fn, body)), want, `${fn} ${JSON.stringify(body).slice(0, 40)}`);
  // Adam's login on Riva's PC, and a new staff member of Riva who may not make corrections
  const adam = await signJwt(claimsFor(2, 1000, Math.floor(Date.now() / 1000), randomUUID()), KEY);
  assert.equal(await answer(await call("list_late_online_payments", {}, adam)), "403 NO_PERMISSION");
  const name = `cash${randomUUID().slice(0, 6)}`;
  assert.equal((await call("add_staff", { p_username: name, p_password: "Cash#2026x" })).status, 200);
  const cashier = (await (await loginAs(name, "Cash#2026x")).json()).token as string;
  assert.equal(await answer(await call("give_back_online_payment", ok, cashier)), "403 NO_PERMISSION");
  assert.deepEqual(sent, [], "the cloud was never asked");
  assert.deepEqual(await answer(await call("list_late_online_payments", {})), late, "a real tablet is still answered");
});

test("a hybrid tablet's Reservation history (0309): who joined is asked of the cloud for staff who view reports; refused here otherwise", { skip }, async (t) => {
  // the cloud stands in for itself (its own side is tested in sql_test/attack/100_bill_history.sql); the login check is this PC's
  const sent: [string, unknown][] = [];
  let reachable = true;
  const guests = { named: [5], guests: [{ id_reservation: 5, nicknames: ["Lana"] }] };
  const cloud = { businessId: () => 1, rpc: async (fn: string, body: unknown) => {
    sent.push([fn, body]);
    if (!reachable) throw new CloudError("CLOUD_UNREACHABLE", 502);
    return guests;
  } } as never;
  const pc = await anotherPc({ history: createHistoryRelay({ db, cloud }) });
  t.after(pc.close);
  const idOwner = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  const owner = await signJwt(claimsFor(1, idOwner, Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const call = (body: unknown, tok = owner) => fetch(`${pc.url}/rest/v1/rpc/list_bill_guests`, { method: "POST",
    body: typeof body === "string" ? body : JSON.stringify(body), headers: { authorization: `Bearer ${tok}`, "content-type": "application/json" } });
  const answer = async (r: Response) => {
    const j = await r.json();
    if (r.status === 200) return j;
    let c = j.code;
    try { c = JSON.parse(j.details).code ?? c; } catch { /* its own code */ }
    return `${r.status} ${c}`;
  };
  assert.deepEqual(await answer(await call({ p_name: "lana", p_ids: [5] })), guests, "the cloud's answer, asked with this PC's login");
  assert.deepEqual(sent, [["list_bill_guests_server", { p_name: "lana", p_ids: [5] }]]);
  assert.deepEqual(await answer(await call({})), guests, "nothing given: both empty");
  reachable = false;
  assert.equal(await answer(await call({ p_ids: [5] })), "502 CLOUD_UNREACHABLE", "no internet: the page shows the bills without them");
  reachable = true;
  // NOTHING STOPS THE PROGRAM: what no app sends is refused here, the cloud is never asked, and a real call is still answered
  sent.length = 0;
  for (const [body, want] of [["{", "400 PGRST102"], ["[]", "400 PGRST102"], ["null", "400 PGRST102"], [{ p_name: 5 }, "400 INVALID_VALUE"],
    [{ p_ids: "5" }, "400 INVALID_VALUE"], [{ p_ids: [5.5] }, "400 INVALID_VALUE"], [{ p_ids: Array(51).fill(1) }, "400 INVALID_VALUE"],
    [{ p_ids: [5], p_id_business: 2 }, "404 PGRST202"], ["x".repeat(5000), "400 PGRST102"]] as [unknown, string][])
    assert.equal(await answer(await call(body)), want, JSON.stringify(body).slice(0, 40));
  const adam = await signJwt(claimsFor(2, 1000, Math.floor(Date.now() / 1000), randomUUID()), KEY);
  assert.equal(await answer(await call({ p_ids: [5] }, adam)), "403 NO_PERMISSION", "another business's login");
  const name = `rep${randomUUID().slice(0, 6)}`;
  assert.equal((await fetch(`${pc.url}/rest/v1/rpc/add_staff`, { method: "POST", body: JSON.stringify({ p_username: name, p_password: "Wait#2026x" }),
    headers: { authorization: `Bearer ${owner}`, "content-type": "application/json" } })).status, 200);
  const waiter = (await (await loginAs(name, "Wait#2026x")).json()).token as string;
  assert.equal(await answer(await call({ p_ids: [5] }, waiter)), "403 NO_PERMISSION", "staff who may not view reports");
  assert.deepEqual(sent, [], "the cloud was never asked");
  assert.deepEqual(await answer(await call({ p_ids: [5] })), guests, "a real tablet is still answered");
});

test("a waiter switched off while their login still lasts: refused at every door this PC answers itself, in both modes, live updates too", { skip }, async (t) => {
  const PC_KEY = "this-pcs-own-key-".padEnd(48, "y"), printed: string[] = [];
  const parts = { printers: { found: async () => [], send: async (id: string) => { printed.push(id); } }, setup: { status: () => ({ stage: "ready" }) } as never,
    updates: { status: () => ({}) as never, updateNow: () => false },
    photos: { store: { businessOf: () => 1, has: () => true } as never, links: { sign: () => "x" } as never } };
  const own = await anotherPc(parts);
  // cloud mode: the same business, asked of "the cloud" (the test's own server, which holds the staff) with the person's login
  const cloudMode = await anotherPc({ ...parts, key: PC_KEY, db: { asLogin: () => { throw new Error("this PC has no staff"); } } as never,
    identity: () => ({ slug: "riva", type: "restaurant", ready: true, mode: "cloud" }), cloud: { url: base, key: "sb_publishable_x", verify: (x, n) => verifyJwt(x, KEY, n) } });
  t.after(() => { own.close(); cloudMode.close(); });
  const owner = await signJwt(claimsFor(1, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id),
    Math.floor(Date.now() / 1000), randomUUID()), KEY);
  const username = `off${randomUUID().slice(0, 8)}`, password = "Waiter#2026";
  const made = await (await post("/rest/v1/rpc/add_staff", { p_username: username, p_password: password }, owner)).json() as { id: number };
  const printersRight = Number((await admin.query("SELECT id FROM public.access_list WHERE code = 'manage_printers'")).rows[0].id);
  assert.equal((await post("/rest/v1/rpc/set_staff_permission", { p_id_staff: made.id, p_id_access_list: printersRight, p_is_active: true }, owner)).status, 200);
  const pass = (await (await loginAs(username, password)).json()).token as string, waiter = await token();
  const set = async (active: boolean, deleted = false) => assert.equal((await post("/rest/v1/rpc/update_staff",
    { p_id_staff: made.id, p_username: username, p_password: null, p_is_active: active, p_is_deleted: deleted }, owner)).status, 200);

  const test1 = { id: "net:00:11:62:aa:bb:01", name: "Kitchen", text: "ok", paper_mm: 80 };
  const doors = (url: string): [string, string, unknown?][] => [["GET", `${url}/printers/v1/found`], ["POST", `${url}/printers/v1/test`, test1], ["GET", `${url}/setup/v1/updates`],
    ["GET", `${url}/setup/v1/status`], ["GET", `${url}/orders/v1/conflicts`],
    // photos are the cloud's own in cloud mode (passed on)
    ...(url === own.url ? [["POST", `${url}/storage/v1/object/sign/products`, { expiresIn: 60, paths: [] }] as [string, string, unknown]] : [])];
  const answers = async (url: string, login: string) => Promise.all(doors(url).map(async ([method, u, body]) =>
    (await fetch(u, { method, body: body ? JSON.stringify(body) : undefined, headers: { authorization: `Bearer ${login}`, "content-type": "application/json" } })).status));

  // the live connection, as the staff app opens it
  const liveHere = createLive({ key: KEY, active: async (_t, c) => Number((await db.asLogin("authenticated", c, (q) => q("SELECT public.fn_rls_staff_business() AS r"))).rows[0].r) === c.id_business });
  const liveServer = createServer(); liveServer.on("upgrade", (q, s, h) => liveHere.upgrade(q, s, h));
  await new Promise<void>((r) => liveServer.listen(0, "127.0.0.1", r));
  const liveListener = listen(DB_URL!, liveHere);
  const client = createClient(`http://127.0.0.1:${(liveServer.address() as { port: number }).port}`, "shop-pc", { accessToken: async () => pass });
  t.after(async () => { client.realtime.disconnect(); liveHere.close(); await liveListener.close(); liveServer.close(); });
  const states: string[] = [];
  await new Promise((r) => setTimeout(r, 100));
  client.channel("bills").on("postgres_changes", { event: "*", schema: "public", table: "reservation" }, () => undefined).subscribe((s) => { states.push(s); });
  for (let i = 0; i < 40 && !states.includes("SUBSCRIBED"); i++) await new Promise((r) => setTimeout(r, 50));
  assert.deepEqual(states, ["SUBSCRIBED"]);

  try {
    assert.deepEqual(await answers(own.url, pass), [200, 200, 200, 200, 200, 200], "while active");
    assert.deepEqual(await answers(cloudMode.url, pass), [200, 200, 200, 200, 200], "while active, cloud mode");
    assert.deepEqual(printed.splice(0), [test1.id, test1.id]);
    for (const url of [own.url, cloudMode.url])
      assert.equal((await fetch(`${url}/printers/v1/test`, { method: "POST", body: JSON.stringify(test1), headers: { authorization: `Bearer ${waiter}` } })).status, 403,
        "an active waiter without manage_printers prints no test");
    await set(false);
    assert.deepEqual(await answers(own.url, pass), [401, 401, 401, 401, 401, 401], "switched off");
    const off = await answers(cloudMode.url, pass);
    assert.deepEqual(off.filter((_, i) => i !== 3), [401, 401, 401, 401], "switched off, cloud mode (the status: the cloud's answer is kept a minute)");
    assert.deepEqual(printed, [], "nothing printed");
    for (let i = 0; i < 40 && states.length < 2; i++) await new Promise((r) => setTimeout(r, 50));
    assert.equal(states.at(-1), "CLOSED", "the open live connection was closed");
    // the PC's own login from before the business moved to the cloud: only the status, which says "log in again"
    const old = await signJwt(claimsFor(1, 1000, Math.floor(Date.now() / 1000), randomUUID()), PC_KEY);
    assert.deepEqual(await answers(cloudMode.url, old), [401, 401, 401, 200, 401]);
    // no internet in cloud mode: never allowed, and never "log in again"; the status still says what is wrong
    const cut = await anotherPc({ ...parts, key: PC_KEY, identity: () => ({ slug: "riva", type: "restaurant", ready: true, mode: "cloud" }),
      cloud: { url: "http://127.0.0.1:9", key: "x", verify: (x, n) => verifyJwt(x, KEY, n) } });
    t.after(cut.close);
    assert.deepEqual(await answers(cut.url, waiter), [502, 502, 502, 200, 502]);
    assert.deepEqual(printed, [], "nothing printed");
  } finally { await set(false, true); }
});
