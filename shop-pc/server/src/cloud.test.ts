// shop-pc/server/src/cloud.test.ts — the shop PC's cloud connection (cloud.ts) against a pretend cloud on this computer:
// it sends the device token and the publishable key, reads the business from the token, and turns every way a call can
// fail into its own code (CLEAR ERRORS): not paired, login refused, unreachable, and the cloud's own codes.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server, type IncomingMessage } from "node:http";
import { mkdtempSync, writeFileSync, rmSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { createCloud, CloudError } from "./cloud.ts";

let server: Server, url = "", dir = "", seen: IncomingMessage[] = [];
let answer: (req: IncomingMessage) => [number, string] = () => [200, "[]"];
const part = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
const TOKEN = `${part({ alg: "HS256" })}.${part({ id_business: 7, login_kind: "server", id_local_server: "x" })}.sig`;

before(async () => {
  dir = mkdtempSync(join(tmpdir(), "fasolya-cloud-"));
  server = createServer((req, res) => { seen.push(req); const [s, b] = answer(req); res.writeHead(s, { "content-type": "application/json", "content-range": "0-0/1" }).end(b); });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  url = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
});
after(() => { server.close(); rmSync(dir, { recursive: true, force: true }); });

const cloudWith = (token: string | null) => {
  const file = join(dir, `t${Math.random()}`);
  if (token !== null) writeFileSync(file, token);
  return createCloud({ url, key: "publishable-key", tokenFile: file });
};
const code = async (p: Promise<unknown>) => { try { await p; return "ok"; } catch (e) { return e instanceof CloudError ? e.code : String(e); } };

test("reads and calls as the device token, with the publishable key; the business comes from the token", async () => {
  const cloud = cloudWith(TOKEN);
  assert.equal(cloud.businessId(), 7);
  seen = [];
  const r = await cloud.read("reservation_order_pending", new URLSearchParams({ select: "id", status: "eq.pending" }), { prefer: "count=exact" });
  assert.deepEqual(r, { status: 200, contentRange: "0-0/1", body: "[]" });
  assert.equal(seen[0].url, "/rest/v1/reservation_order_pending?select=id&status=eq.pending");
  assert.equal(seen[0].headers.authorization, `Bearer ${TOKEN}`);
  assert.equal(seen[0].headers.apikey, "publishable-key");
  assert.equal(seen[0].headers.prefer, "count=exact");
  answer = () => [200, '[{"id":1,"status":"approved"}]'];
  assert.deepEqual(await cloud.rpc("set_pending_order_status", { p_items: [] }), [{ id: 1, status: "approved" }]);
  assert.equal(seen[1].method, "POST");
  assert.equal(seen[1].url, "/rest/v1/rpc/set_pending_order_status");
});

test("every way it fails has its own code", async () => {
  assert.equal(cloudWith(null).businessId(), null, "not paired: no business");
  assert.equal(await code(cloudWith(null).rpc("x", {})), "CLOUD_NOT_PAIRED");
  assert.equal(await code(cloudWith("not a token").read("customer", new URLSearchParams())), "CLOUD_NOT_PAIRED");
  const cloud = cloudWith(TOKEN);
  answer = () => [400, JSON.stringify({ code: "P0001", message: "replaced", details: JSON.stringify({ code: "SERVER_REPLACED" }) })];
  assert.equal(await code(cloud.rpc("set_pending_order_status", {})), "SERVER_REPLACED", "the cloud's own code");
  answer = () => [401, JSON.stringify({ code: "PGRST301", message: "JWT expired" })];
  assert.equal(await code(cloud.rpc("set_pending_order_status", {})), "CLOUD_LOGIN_REFUSED", "never LOGIN_AGAIN: that would sign the tablet out");
  answer = () => [503, JSON.stringify({ code: "P0001", message: "x", details: JSON.stringify({ code: "SERVER_REPLACED" }) })];
  await assert.rejects(cloud.rpc("x", {}), (e: CloudError) => e.code === "SERVER_REPLACED" && e.status === 502, "a cloud 503 reaches the tablet as 502");
  answer = () => [502, "<html>bad gateway</html>"];
  assert.equal(await code(cloud.read("customer", new URLSearchParams())), "CLOUD_UNREACHABLE");
  const gone = createCloud({ url: "http://127.0.0.1:9", key: "k", tokenFile: join(dir, "none") });
  writeFileSync(join(dir, "none"), TOKEN);
  assert.equal(await code(gone.read("customer", new URLSearchParams())), "CLOUD_UNREACHABLE", "no answer at all");
});

test("GUARD: the PC never answers 503 or 520, which Supabase's client retries while the screen hangs on loading", () => {
  for (const f of ["cloud.ts", "orders.ts", "server.ts"]) {
    const src = readFileSync(new URL(f, import.meta.url), "utf8").replace(/\/\/.*$/gm, "").replace(/\/\*[\s\S]*?\*\//g, "");
    assert.doesNotMatch(src, /\b(503|520)\b/, f);
  }
});
