// shop-pc/server/src/start/pairing.test.ts — pairing (pairing.ts) against a pretend cloud on this computer: a staff member asks,
// the PC waits for the owner, gets its two logins once approved and renews them each day; a PC the owner said no to may
// ask again; a PC switched off stops for good; TRYING HYBRID AGAIN: only the owner empties it, and it asks again as a new PC.
// No file about the business (owner, 2026-12-03): after a restart it knows where it stands from its own database or the cloud;
// and SHOP PC SECRET RULE: another machine cannot be this PC.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { readdirSync, readFileSync } from "node:fs";
import { createPairing, PairingError, pcId, pcSecret, type OwnCopy } from "./pairing.ts";

let server: Server, url = "";
/** The pretend cloud: the business "riva" (id 7) and the PC ids it knows; it makes a PC's id from the secret it sends, as the
 *  database does (fn_shop_pc_id). */
const cloud = { active: null as string | null, pending: null as string | null, closed: false, lose: null as "answer" | "half" | null, calls: [] as { path: string; body: Record<string, unknown>; auth?: string }[] };

before(async () => {
  server = createServer((req, res) => {
    let raw = "";
    req.on("data", (c) => { raw += c; });
    req.on("end", () => {
      const body = JSON.parse(raw || "{}") as Record<string, unknown>;
      cloud.calls.push({ path: req.url ?? "", body, auth: req.headers.authorization });
      const send = (s: number, b: object) => res.writeHead(s, { "content-type": "application/json" }).end(JSON.stringify(b));
      if (req.url === "/functions/v1/staff-login" && body.kind === "server") {
        const id = pcId(String(body.secret));
        if (id === cloud.active) {
          if (cloud.closed) return send(403, { code: "BUSINESS_CLOSED" });
          return send(200, { server_token: "s.t.1", sync_token: "y.t.1", expires_at: Math.floor(Date.now() / 1000) + 86400, id_business: 7, slug: "riva",
            type: "restaurant", sync_type: "cloud", switch_requested_to: null });
        }
        return send(403, id === cloud.pending ? { code: "SERVER_NOT_APPROVED", slug: "riva", asked_by: "ali", asked_at: "2026-12-03T09:10:00+00:00" }
          : { code: "SERVER_NOT_ACTIVE" });
      }
      if (req.url === "/functions/v1/staff-login") {
        return body.password === "Right#2026" ? send(200, { token: "staff.token.x", is_admin: body.username === "owner" })
          : send(401, { code: "WRONG_LOGIN", retry_after: null });
      }
      if (req.url === "/rest/v1/rpc/request_local_server") {
        if (req.headers.authorization !== "Bearer staff.token.x") return send(401, { code: "PGRST301", message: "JWT" });
        if (pcId(String(body.p_secret)) === cloud.active) return send(400, { message: "x", details: JSON.stringify({ code: "INVALID_VALUE" }) });
        cloud.pending = pcId(String(body.p_secret));
        // saved, but the connection is cut before its answer, or in the middle of it
        if (cloud.lose === "half") { res.writeHead(200, { "content-type": "application/json", "content-length": "500" }); res.write("{"); setTimeout(() => res.destroy(), 20); return; }
        if (cloud.lose) return res.destroy();
        return send(200, { pending_local_server: cloud.pending });
      }
      send(404, {});
    });
  });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  url = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
});
after(() => { server.close(); });

const code = async (p: Promise<unknown>) => { try { await p; return "ok"; } catch (e) { return e instanceof PairingError ? e.code : String(e); } };


/** A PC: its key, the moment its database was built, and what that database holds. */
const machine = (over: { key?: string; built?: string; copy?: OwnCopy | null } = {}) => {
  const m = { key: "this-pc's-key", built: "20261203091000000001", copy: null as OwnCopy | null, opened: [] as number[], ...over };
  return { ...m, start: (at = url) => createPairing({ key: m.key, cloudUrl: at, cloudKey: "k",
    own: { read: async () => ({ built: m.built, copy: m.copy }), open: async (id) => { m.opened.push(id); } } }), set: (o: Partial<typeof m>) => Object.assign(m, o), m };
};
const forget = () => Object.assign(cloud, { active: null, pending: null, closed: false, lose: null, calls: [] });
const copyOf = (pc: string, over: Partial<OwnCopy> = {}): OwnCopy => ({ id_business: 7, slug: "riva", type: "restaurant", pc, replaced: false, stage: "ready", ...over });

test("ask, wait for the owner, then hold both logins; a restart saves nothing and asks the cloud", async () => {
  forget();
  const pc = machine(), p = await pc.start(), id = p.state().id_local_server;
  assert.equal(p.stage(), "unpaired");
  assert.equal(await p.renew(), false);
  assert.equal(p.stage(), "unpaired", "the cloud knows no such PC");
  const before = cloud.calls.length;
  await p.renew();
  assert.equal(cloud.calls.length, before, "and is not asked again until somebody asks for this PC");
  assert.equal(await code(p.ask("riva", "ali", "wrong")), "WRONG_LOGIN", "a wrong password asks nothing");
  assert.equal(cloud.pending, null);
  await p.ask(" Riva ", "Ali", "Right#2026");
  assert.equal(cloud.pending, id, "the PC asked for itself, as the staff member");
  assert.equal(p.stage(), "waiting");
  const restarted = await pc.start();
  await restarted.renew();
  assert.deepEqual([restarted.stage(), restarted.state().slug, restarted.state().asked_by, restarted.state().asked_at],
    ["waiting", "riva", "ali", "2026-12-03T09:10:00+00:00"], "a restart while it waits: the cloud says who asked and when");
  cloud.active = id; cloud.pending = null;    // the owner approves it
  assert.equal(await p.renew(), true);
  assert.equal(p.stage(), "approved");
  assert.deepEqual(p.identity(), { slug: "riva", type: "restaurant", id_business: 7 });
  assert.deepEqual([p.login("server"), p.login("sync")], ["s.t.1", "y.t.1"]);
  const asked = cloud.calls.length;
  assert.equal(await p.renew(), false, "logins with more than 12 hours left are kept");
  assert.equal(cloud.calls.length, asked, "and the cloud is not even asked");
  const again = await pc.start();
  assert.equal(again.state().id_local_server, id, "the same PC after a restart");
  assert.equal(again.login("server"), null, "its logins were only in memory");
  assert.equal(await code(again.ask("riva", "ali", "Right#2026")), "ALREADY_PAIRED", "a login typed before the cloud answered changes nothing");
  assert.deepEqual([again.stage(), again.identity()?.slug, again.login("server")], ["approved", "riva", "s.t.1"], "the cloud said which business it serves");
});

// before: the PC never asked the cloud again and refused every new try (INVALID_VALUE) until it was restarted
test("the request was saved but its answer was lost: the PC asks the cloud where it stands until it knows", async () => {
  for (const lose of ["answer", "half"] as const) {
    forget();
    const p = await machine().start(), id = p.state().id_local_server;
    await p.renew();   // just started: the cloud knows no such PC
    cloud.lose = lose;
    assert.equal(await code(p.ask("riva", "ali", "Right#2026")), "CLOUD_UNREACHABLE", lose);
    assert.deepEqual([cloud.pending, p.stage()], [id, "unpaired"], "the cloud has it, the PC does not know");
    cloud.lose = null;
    await p.renew();   // the next look, within a minute
    assert.deepEqual([p.stage(), p.state().asked_by], ["waiting", "ali"], "with nothing typed again");
    cloud.active = id; cloud.pending = null;
    await p.renew();
    assert.equal(p.stage(), "approved");
  }
});

test("the answer was lost and the owner approved meanwhile: asked again or not, the PC goes on; a request never saved is asked about until then", async () => {
  forget();
  const p = await machine().start(), id = p.state().id_local_server;
  await p.renew();
  cloud.lose = "answer";
  await code(p.ask("riva", "ali", "Right#2026"));
  cloud.lose = null;
  const late = cloud.pending; cloud.pending = null;   // the cloud saves it only after the PC's next look
  await p.renew();
  assert.equal(p.stage(), "unpaired");
  cloud.pending = late;
  await p.renew();
  assert.equal(p.stage(), "waiting", "one look too early is not the last one");
  const q = await machine().start();
  await forget(); await q.renew();
  cloud.lose = "answer";
  await code(q.ask("riva", "ali", "Right#2026"));
  Object.assign(cloud, { lose: null, pending: null, active: id });   // the owner approved it
  assert.equal(await code(q.ask("riva", "ali", "Right#2026")), "ALREADY_PAIRED", "Sara types her login again");
  assert.deepEqual([q.stage(), q.identity()?.slug], ["approved", "riva"], "and the page shows the PC set up");
});

test("a hybrid PC knows its business from its own database, also without internet", async () => {
  forget();
  const pc = machine(), id = (await pc.start()).state().id_local_server;
  pc.set({ copy: copyOf(id) });
  const p = await pc.start("http://127.0.0.1:9");
  assert.deepEqual([p.stage(), p.state().sync_type, p.identity()?.id_business], ["ready", "hybrid", 7]);
  assert.equal(await code(p.renew()), "CLOUD_UNREACHABLE");
  assert.equal(p.stage(), "ready", "the restaurant works on");
  pc.set({ copy: copyOf(id, { stage: "moved" }) });
  const moved = await pc.start("http://127.0.0.1:9");
  assert.deepEqual([moved.stage(), moved.state().moved, moved.state().sync_type], ["approved", true, "cloud"], "moved back to the cloud: its old copy is never opened");
  pc.set({ copy: copyOf(id, { replaced: true }) });
  assert.equal((await pc.start("http://127.0.0.1:9")).stage(), "replaced", "switched off stays switched off");
});

test("a restart in the middle of the first copy: never taken for a whole one, gone on once the cloud says so", async () => {
  forget();
  const pc = machine(), id = (await pc.start()).state().id_local_server;
  pc.set({ copy: copyOf(id, { stage: "half" }) });
  const p = await pc.start();
  assert.deepEqual([p.stage(), p.state().sync_type, p.state().local_ready], ["approved", null, false], "no orders on half a business, and not the cloud's either");
  await p.renew();
  assert.equal(p.stage(), "replaced", "the owner went back to the cloud meanwhile: emptied first, never gone on from");
});

test("the copy is done: the PC works in hybrid from this moment, not from its next look at the cloud half an hour later", async () => {
  forget();
  const pc = machine(), p = await pc.start();
  cloud.active = p.state().id_local_server;
  await p.renew();
  assert.equal(p.state().sync_type, "cloud");
  await p.markReady();
  assert.deepEqual(pc.m.opened, [7], "its own database says so too");
  assert.deepEqual([p.stage(), p.state().sync_type, p.state().switch_requested_to], ["ready", "hybrid", null], "before: emergency mode waited for the next look (main.ts)");
});

// SHOP PC SECRET RULE: what somebody who is not at the PC can know is its id (the Log, the owner's screen) and the link name
test("another machine cannot be this PC: not with its id, not with a copy of its database, not with a staff login", async () => {
  forget();
  const pc = machine(), real = await pc.start(), id = real.state().id_local_server;
  cloud.active = id;
  await real.renew();
  assert.equal(real.stage(), "approved");
  assert.ok(!JSON.stringify([real.state(), real.identity()]).includes(pcSecret(pc.key, pc.built)), "the secret is in nothing the setup page shows");
  const thief = await machine({ key: "another-pc's-key" }).start();
  assert.notEqual(thief.state().id_local_server, id, "another key, another PC");
  await thief.renew();
  assert.deepEqual([thief.stage(), thief.login("server")], ["unpaired", null], "the cloud gives it nothing");
  const r = await fetch(`${url}/functions/v1/staff-login`, { method: "POST", body: JSON.stringify({ kind: "server", slug: "riva", secret: id }) });
  assert.deepEqual([r.status, await r.json()], [403, { code: "SERVER_NOT_ACTIVE" }], "the id sent as if it were the secret");
  const copied = await machine({ key: "another-pc's-key", copy: copyOf(id) }).start();
  assert.equal(copied.stage(), "replaced", "the database copied to another machine: it takes no orders");
  await thief.ask("riva", "ali", "Right#2026");
  assert.deepEqual([thief.stage(), cloud.active, thief.login("server")], ["waiting", id, null], "with a staff login it only waits, and the real PC keeps working");
});

test("the id is the one the cloud's database makes from the same secret", () => {
  // the same pair in sql_test/attack/43_pairing.sql (P09): changed on one side only, no PC would ever be known again
  assert.equal(pcId("fasolya-test-secret-of-a-shop-pc-0123456789"), "d7517a10-450f-1622-0f55-1471fa898376");
  assert.match(pcSecret("key", "20261203"), /^[A-Za-z0-9_-]{43}$/, "the shape the cloud takes");
});

test("GUARD: the shop PC writes no file about its business or its logins", () => {
  for (const f of readdirSync(new URL("../", import.meta.url), { recursive: true, encoding: "utf8" }).filter((x) => x.endsWith(".ts") && !x.endsWith(".test.ts") && x !== "main.ts"))
    assert.doesNotMatch(readFileSync(new URL(`../${f}`, import.meta.url), "utf8"), /(writeFile|renameSync|join)[^\n]*(pairing\.json|-token)/, f);
});

// before: min(applied_at) picked a newer migration applied while the OS clock was behind install time (e.g. a dead clock
// battery after a power cut), changing this PC's secret and permanently marking it SERVER_REPLACED
test("GUARD: ownDatabase reads the first migration's timestamp by version, never min(applied_at)", () => {
  const src = readFileSync(new URL("./pairing.ts", import.meta.url), "utf8");
  assert.doesNotMatch(src, /min\s*\(\s*applied_at\s*\)/i, "min(applied_at) breaks on a backward clock jump before an update");
  assert.match(src, /FROM public\.schema_migration ORDER BY version ASC LIMIT 1/, "always uses migration #1's timestamp");
});

test("the owner says no (or another PC asked later): the PC may ask again; a PC switched off stops for good", async () => {
  forget();
  const p = await machine().start();
  await p.ask("riva", "ali", "Right#2026");
  cloud.pending = null;   // the owner rejected it
  await p.renew();
  assert.equal(p.stage(), "request_gone");
  p.startOver();
  assert.equal(p.stage(), "unpaired");
  await p.ask("riva", "ali", "Right#2026");
  cloud.active = p.state().id_local_server; cloud.pending = null;
  await p.renew(true);
  assert.equal(p.stage(), "approved");
  cloud.active = "another-pc";   // a newer PC was approved
  await p.renew(true);
  assert.equal(p.stage(), "replaced");
  assert.equal(await p.renew(true), false, "a switched-off PC asks for nothing more");
  assert.equal(await code(Promise.resolve().then(() => p.startOver())), "SERVER_REPLACED");
});

test("a closed business; and no internet changes nothing", async () => {
  forget();
  const pc = machine(), p = await pc.start();
  await p.ask("riva", "ali", "Right#2026");
  cloud.active = p.state().id_local_server; cloud.closed = true;
  await p.renew(true);
  assert.equal(p.stage(), "closed");
  const restarted = await pc.start();
  await restarted.renew();
  assert.equal(restarted.stage(), "closed", "also after a restart");
  const gone = await machine().start("http://127.0.0.1:9");
  assert.equal(await code(gone.ask("riva", "ali", "Right#2026")), "CLOUD_UNREACHABLE");
  assert.equal(gone.stage(), "unpaired");
});

test("starting again: only the owner's own login empties the PC; then it is a new PC that asks at once", async () => {
  forget();
  const pc = machine(), p = await pc.start();
  let emptied = 0;
  const empty = async () => { emptied++; pc.set({ built: "20261203180000000002", copy: null }); };   // dropped and built again (fresh.ts)
  assert.equal(await code(p.startAgain("owner", "Right#2026", empty)), "INVALID_VALUE", "a PC never paired has nothing to start again");
  await p.ask("riva", "ali", "Right#2026");
  cloud.active = p.state().id_local_server; cloud.pending = null;
  await p.renew(true);
  const oldId = p.state().id_local_server;
  assert.equal(await code(p.startAgain("owner", "wrong", empty)), "WRONG_LOGIN", "a wrong password");
  assert.equal(await code(p.startAgain("ali", "Right#2026", empty)), "OWNER_ONLY", "a staff member's login");
  assert.equal(emptied, 0, "neither erased anything");
  assert.equal(p.state().id_local_server, oldId);
  await p.startAgain("owner", "Right#2026", empty);
  assert.equal(emptied, 1, "the owner's login emptied it");
  assert.notEqual(p.state().id_local_server, oldId, "a new PC");
  assert.equal(cloud.pending, p.state().id_local_server, "which asked at once, as the owner");
  assert.equal(p.stage(), "waiting", "and waits for the owner's approval");
  assert.equal(p.state().paired, false);
  assert.deepEqual([p.login("server"), p.login("sync")], [null, null], "the old cloud logins are gone");
  cloud.active = p.state().id_local_server; cloud.pending = null;
  await p.renew(true);
  cloud.lose = "answer";
  assert.equal(await code(p.startAgain("owner", "Right#2026", async () => { pc.set({ built: "20261203190000000003" }); })), "CLOUD_UNREACHABLE");
  await p.renew();
  assert.equal(p.stage(), "waiting", "emptied, and the answer to its request lost: the cloud tells it");
});

test("signing out: only the owner empties the PC and leaves it unpaired; hybrid verifies locally offline; closed works at the PC itself", async () => {
  forget();
  const pc = machine(), p = await pc.start();
  let emptied = 0;
  const empty = async () => { emptied++; pc.set({ built: `2026120319000000000${emptied}`, copy: null }); };
  assert.equal(await code(p.signOut({ username: "owner", password: "Right#2026" }, empty)), "INVALID_VALUE", "unpaired has nothing to sign out");
  await p.ask("riva", "ali", "Right#2026");
  assert.equal(await code(p.signOut({ username: "owner", password: "Right#2026" }, empty)), "INVALID_VALUE", "waiting uses startOver, not signOut");
  cloud.active = p.state().id_local_server; cloud.pending = null;
  await p.renew(true);
  const oldId = p.state().id_local_server;
  assert.equal(await code(p.signOut({ username: "owner", password: "wrong" }, empty)), "WRONG_LOGIN");
  assert.equal(await code(p.signOut({ username: "ali", password: "Right#2026" }, empty)), "OWNER_ONLY");
  assert.equal(emptied, 0, "neither erased anything");
  await p.signOut({ username: "owner", password: "Right#2026" }, empty);
  assert.equal(emptied, 1);
  assert.notEqual(p.state().id_local_server, oldId, "a new unpaired PC");
  assert.equal(p.stage(), "unpaired");
  assert.equal(cloud.pending, null, "does not re-request pairing");
  assert.deepEqual([p.login("server"), p.login("sync")], [null, null]);
  const callsAfter = cloud.calls.length;
  assert.equal(await p.renew(), false, "stays quiet until paired again");
  assert.equal(cloud.calls.length, callsAfter);

  // hybrid PC offline: checks password locally via verifyLocal
  const hpc = machine(), hid = (await hpc.start()).state().id_local_server;
  hpc.set({ copy: copyOf(hid) });
  const hp = await hpc.start("http://127.0.0.1:9");
  assert.equal(hp.stage(), "ready");
  const verifyLocal = async (_s: string, u: string, pw: string) =>
    pw === "Right#2026" ? { ok: true, is_admin: u === "owner" } : { ok: false, code: "WRONG_LOGIN" };
  let hEmptied = 0;
  const hEmpty = async () => { hEmptied++; hpc.set({ built: "20261203199900000001", copy: null }); };
  assert.equal(await code(hp.signOut({ username: "owner", password: "bad", verifyLocal }, hEmpty)), "WRONG_LOGIN");
  assert.equal(await code(hp.signOut({ username: "ali", password: "Right#2026", verifyLocal }, hEmpty)), "OWNER_ONLY");
  assert.equal(hEmptied, 0);
  await hp.signOut({ username: "owner", password: "Right#2026", verifyLocal }, hEmpty);
  assert.deepEqual([hEmptied, hp.stage()], [1, "unpaired"]);

  // closed business: logins are refused by DB, so only at the PC itself (allowWithoutLogin)
  forget();
  const cpc = machine(), cp = await cpc.start();
  cloud.active = cp.state().id_local_server; cloud.closed = true;
  await cp.renew(true);
  assert.equal(cp.stage(), "closed");
  let cEmptied = 0;
  const cEmpty = async () => { cEmptied++; cpc.set({ built: "20261203199900000002", copy: null }); };
  assert.equal(await code(cp.signOut({ allowWithoutLogin: false }, cEmpty)), "OWNER_ONLY", "refused from another device");
  assert.equal(cEmptied, 0);
  await cp.signOut({ allowWithoutLogin: true }, cEmpty);
  assert.deepEqual([cEmptied, cp.stage()], [1, "unpaired"]);
});
