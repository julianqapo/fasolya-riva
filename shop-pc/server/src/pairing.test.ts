// shop-pc/server/src/pairing.test.ts — pairing (pairing.ts) against a pretend cloud on this computer: a staff member asks,
// the PC waits for the owner, gets its two logins once approved and renews them each day; a PC the owner said no to may
// ask again; a PC switched off stops for good; nothing a person typed is kept; TRYING HYBRID AGAIN: only the owner empties
// it, and it asks again as a new PC.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { mkdtempSync, readFileSync, rmSync, statSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { createPairing, PairingError } from "./pairing.ts";

let server: Server, url = "", dir = "";
/** The pretend cloud: the business "riva" (id 7) and the PC ids it knows. */
const cloud = { active: null as string | null, pending: null as string | null, closed: false, calls: [] as { path: string; body: Record<string, unknown>; auth?: string }[] };

before(async () => {
  dir = mkdtempSync(join(tmpdir(), "fasolya-pairing-"));
  server = createServer((req, res) => {
    let raw = "";
    req.on("data", (c) => { raw += c; });
    req.on("end", () => {
      const body = JSON.parse(raw || "{}") as Record<string, unknown>;
      cloud.calls.push({ path: req.url ?? "", body, auth: req.headers.authorization });
      const send = (s: number, b: object) => res.writeHead(s, { "content-type": "application/json" }).end(JSON.stringify(b));
      if (req.url === "/functions/v1/staff-login" && body.kind === "server") {
        if (body.slug !== "riva") return send(403, { code: "SERVER_NOT_ACTIVE" });
        if (body.id_local_server === cloud.active) {
          if (cloud.closed) return send(403, { code: "BUSINESS_CLOSED" });
          return send(200, { server_token: "s.t.1", sync_token: "y.t.1", expires_at: Math.floor(Date.now() / 1000) + 86400, id_business: 7,
            type: "restaurant", sync_type: "cloud", switch_requested_to: null });
        }
        return send(403, { code: body.id_local_server === cloud.pending ? "SERVER_NOT_APPROVED" : "SERVER_NOT_ACTIVE" });
      }
      if (req.url === "/functions/v1/staff-login") {
        return body.password === "Right#2026" ? send(200, { token: "staff.token.x", is_admin: body.username === "owner" })
          : send(401, { code: "WRONG_LOGIN", retry_after: null });
      }
      if (req.url === "/rest/v1/rpc/request_local_server") {
        if (req.headers.authorization !== "Bearer staff.token.x") return send(401, { code: "PGRST301", message: "JWT" });
        cloud.pending = String(body.p_id_local_server);
        return send(200, { pending_local_server: cloud.pending });
      }
      send(404, {});
    });
  });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  url = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
});
after(() => { server.close(); rmSync(dir, { recursive: true, force: true }); });

const code = async (p: Promise<unknown>) => { try { await p; return "ok"; } catch (e) { return e instanceof PairingError ? e.code : String(e); } };

test("ask, wait for the owner, then hold both logins; the id and the pairing survive a restart", async () => {
  const data = join(dir, "a");
  const p = createPairing({ dataDir: data, cloudUrl: url, cloudKey: "k" });
  const id = p.state().id_local_server;
  assert.equal(p.stage(), "unpaired");
  assert.equal(await code(p.ask("riva", "ali", "wrong")), "WRONG_LOGIN", "a wrong password asks nothing");
  assert.equal(cloud.pending, null);
  await p.ask(" Riva ", "Ali", "Right#2026");
  assert.equal(cloud.pending, id, "the PC asked with its own id, as the staff member");
  assert.equal(p.stage(), "waiting");
  assert.ok(!readFileSync(join(data, "pairing.json"), "utf8").includes("Right#2026"), "the password is never kept");
  await p.renew();
  assert.equal(p.stage(), "waiting", "until the owner approves");
  cloud.active = id; cloud.pending = null;    // the owner approves it
  assert.equal(await p.renew(), true);
  assert.equal(p.stage(), "approved");
  assert.deepEqual(p.identity(), { slug: "riva", type: "restaurant", id_business: 7 });
  assert.equal(readFileSync(join(data, "cloud-token"), "utf8"), "s.t.1");
  assert.equal(readFileSync(join(data, "sync-token"), "utf8"), "y.t.1");
  assert.equal(statSync(join(data, "sync-token")).mode & 0o077, 0, "only this program may read the logins");
  const again = createPairing({ dataDir: data, cloudUrl: url, cloudKey: "k" });
  assert.equal(again.state().id_local_server, id, "the same PC after a restart");
  assert.equal(again.stage(), "approved");
  const before = cloud.calls.length;
  assert.equal(await again.renew(), false, "logins with more than 12 hours left are kept");
  assert.equal(cloud.calls.length, before, "and the cloud is not even asked");
  assert.equal(await code(again.ask("riva", "ali", "Right#2026")), "ALREADY_PAIRED");
});

test("the owner says no (or another PC asked later): the PC may ask again; a PC switched off stops for good", async () => {
  const p = createPairing({ dataDir: join(dir, "b"), cloudUrl: url, cloudKey: "k" });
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
  const p = createPairing({ dataDir: join(dir, "c"), cloudUrl: url, cloudKey: "k" });
  await p.ask("riva", "ali", "Right#2026");
  cloud.active = p.state().id_local_server; cloud.closed = true;
  await p.renew(true);
  assert.equal(p.stage(), "closed");
  cloud.closed = false;
  const gone = createPairing({ dataDir: join(dir, "d"), cloudUrl: "http://127.0.0.1:9", cloudKey: "k" });
  assert.equal(await code(gone.ask("riva", "ali", "Right#2026")), "CLOUD_UNREACHABLE");
  assert.equal(gone.stage(), "unpaired");
});

test("starting again: only the owner's own login empties the PC; then it is a new PC that asks at once", async () => {
  const data = join(dir, "again");
  const p = createPairing({ dataDir: data, cloudUrl: url, cloudKey: "k" });
  let emptied = 0;
  const empty = async () => { emptied++; };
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
  assert.notEqual(p.state().id_local_server, oldId, "a new PC id");
  assert.equal(cloud.pending, p.state().id_local_server, "which asked at once, as the owner");
  assert.equal(p.stage(), "waiting", "and waits for the owner's approval");
  assert.equal(p.state().paired, false);
  assert.throws(() => readFileSync(join(data, "cloud-token"), "utf8"), "the old cloud logins are gone");
  assert.throws(() => readFileSync(join(data, "sync-token"), "utf8"));
  assert.ok(!readFileSync(join(data, "pairing.json"), "utf8").includes("Right#2026"), "the password is kept nowhere");
});
