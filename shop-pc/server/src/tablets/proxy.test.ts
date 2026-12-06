// shop-pc/server/src/tablets/proxy.test.ts — cloud mode with a shop PC (proxy.ts): a request is passed on to a pretend cloud as it
// came, with the cloud's publishable key in place of the app's "shop-pc"; an anonymous call carries that key; the staff
// login of another business is refused here; the cloud's answer comes back as it is; no internet says CLOUD_UNREACHABLE;
// a login this PC signed before the business moved back to the cloud is told to log in again.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server, type ServerResponse } from "node:http";
import { passOn, passedOn } from "./proxy.ts";
import { endlessUpload } from "../tests/endless-upload.ts";
import { createHandler } from "./server.ts";
import { signJwt } from "./jwt.ts";

let cloud: Server, pc: Server, cloudUrl = "", pcUrl = "";
let long: ServerResponse | null = null;   // an answer the cloud is still sending
const seen: { method?: string; url?: string; apikey?: string; auth?: string; body: string }[] = [];

before(async () => {
  cloud = createServer((req, res) => {
    // an answer on a slow line: a part every 40 ms, 6 parts, longer in all than the PC waits for the start or between parts
    if (req.url === "/rest/v1/slow") {
      res.writeHead(200, { "content-type": "application/json" });
      let n = 0;
      const t = setInterval(() => { if (++n < 6) res.write(`${n},`); else { clearInterval(t); res.end("end"); } }, 40);
      return;
    }
    // an upload on a slow line: its answer can only begin once the whole body went up, 200 ms here
    if (req.url === "/storage/v1/object/slow-upload") {
      req.resume();
      req.on("end", () => setTimeout(() => res.writeHead(200, { "content-type": "application/json" }).end('{"Key":"x"}'), 200));
      return;
    }
    if (req.url === "/rest/v1/silent") { res.writeHead(200, { "content-type": "application/json" }); res.write("first,"); return; }
    if (req.url === "/rest/v1/long") { res.writeHead(200, { "content-type": "application/json" }); res.write("first,"); long = res; return; }
    let body = "";
    req.on("data", (c) => { body += c; });
    req.on("end", () => {
      seen.push({ method: req.method, url: req.url, apikey: String(req.headers.apikey), auth: String(req.headers.authorization), body });
      res.writeHead(200, { "content-type": "application/json", "content-range": "0-0/1", "x-secret": "never passed" }).end('{"ok":true}');
    });
  });
  await new Promise<void>((r) => cloud.listen(0, "127.0.0.1", r));
  cloudUrl = `http://127.0.0.1:${(cloud.address() as { port: number }).port}`;
  pc = createServer((req, res) => void passOn(req, res, { cloudUrl, cloudKey: "sb_publishable_x", slug: "riva" }));
  await new Promise<void>((r) => pc.listen(0, "127.0.0.1", r));
  pcUrl = `http://127.0.0.1:${(pc.address() as { port: number }).port}`;
});
after(() => { pc.closeAllConnections(); cloud.closeAllConnections(); pc.close(); cloud.close(); });

test("only the cloud's own paths are passed on", () => {
  assert.ok(passedOn("/rest/v1/rpc/send_order") && passedOn("/auth/v1/otp") && passedOn("/storage/v1/object/x") && passedOn("/functions/v1/staff-login"));
  assert.ok(!passedOn("/setup/v1/status") && !passedOn("/printers/v1/found") && !passedOn("/floor/") && !passedOn("/realtime/v1/websocket"));
});

test("a call goes on as it came, with the cloud's key; the answer comes back", async () => {
  const r = await fetch(`${pcUrl}/rest/v1/rpc/send_order?x=1`, { method: "POST", headers: { apikey: "shop-pc", authorization: "Bearer staff.jwt", "content-type": "application/json" },
    body: '{"p_lines":[]}' });
  assert.equal(r.status, 200);
  assert.equal(await r.text(), '{"ok":true}');
  assert.equal(r.headers.get("content-range"), "0-0/1");
  assert.equal(r.headers.get("x-secret"), null, "only the known headers come back");
  const s = seen.at(-1)!;
  assert.deepEqual([s.method, s.url, s.apikey, s.auth, s.body], ["POST", "/rest/v1/rpc/send_order?x=1", "sb_publishable_x", "Bearer staff.jwt", '{"p_lines":[]}']);
});

test("an anonymous call carries the cloud's publishable key, never the app's word shop-pc", async () => {
  await fetch(`${pcUrl}/auth/v1/otp`, { method: "POST", headers: { apikey: "shop-pc", authorization: "Bearer shop-pc" }, body: "{}" });
  assert.equal(seen.at(-1)!.auth, "Bearer sb_publishable_x");
});

test("the cloud's answer is passed on as it arrives, never gathered in this PC's memory; cut off halfway, it is cut off here too", async () => {
  const ask = async () => {
    const reader = (await fetch(`${pcUrl}/rest/v1/long`, { signal: AbortSignal.timeout(5_000) })).body!.getReader();
    // before, nothing came until the cloud had sent everything: a read of every bill was held here whole, once per tablet asking
    assert.equal(new TextDecoder().decode((await reader.read()).value), "first,", "the first part is here while the cloud still sends");
    return reader;
  };
  const whole = await ask();
  long!.end("last");
  assert.equal(new TextDecoder().decode((await whole.read()).value), "last");
  assert.equal((await whole.read()).done, true);
  const cut = await ask();
  long!.destroy();
  await assert.rejects(cut.read(), "half an answer never looks like a whole one");
  assert.equal((await fetch(`${pcUrl}/rest/v1/place`)).status, 200, "and the next person is answered");
});

// before, the whole answer had 30 seconds: a 1 MB photo on a weak line was cut at 30 seconds every time, while it still came
test("a slow answer still coming is passed on whole; one that stops coming is cut", async () => {
  const slowPc = createServer((req, res) => void passOn(req, res, { cloudUrl, cloudKey: "k", slug: "riva", answerMs: 150, quietMs: 150 }));
  await new Promise<void>((r) => slowPc.listen(0, "127.0.0.1", r));
  const at = `http://127.0.0.1:${(slowPc.address() as { port: number }).port}`;
  const slow = await fetch(`${at}/rest/v1/slow`);
  assert.equal(await slow.text(), "1,2,3,4,5,end", "240 ms in all, more than the 150 ms: whole, since a part came every 40 ms");
  const silent = await fetch(`${at}/rest/v1/silent`);
  await assert.rejects(silent.text(), "nothing more for 150 ms: cut, never taken for a whole answer");
  slowPc.closeAllConnections(); slowPc.close();
});

// before, the 30 seconds for the answer's start also held the upload: a 1 MB photo on a weak line was cut at 30 seconds every time
test("an upload on a slow line is waited for by its size; a small call that gets no answer is still cut", async (t) => {
  const slowPc = createServer((req, res) => void passOn(req, res, { cloudUrl, cloudKey: "k", slug: "riva", answerMs: 150, quietMs: 150, slowestBytesPerMs: 1000 }));
  await new Promise<void>((r) => slowPc.listen(0, "127.0.0.1", r));
  t.after(() => { slowPc.closeAllConnections(); slowPc.close(); });
  const at = `http://127.0.0.1:${(slowPc.address() as { port: number }).port}/storage/v1/object/slow-upload`;
  const photo = await fetch(at, { method: "POST", body: new Uint8Array(200 * 1024) });
  assert.deepEqual([photo.status, await photo.json()], [200, { Key: "x" }], "200 KB at the slowest speed is 205 ms more: the 200 ms are waited for");
  const small = await fetch(at, { method: "POST", body: "{}" });
  assert.deepEqual([small.status, (await small.json()).code], [502, "CLOUD_UNREACHABLE"], "2 bytes add nothing: no answer in 150 ms is no internet");
});

test("nothing larger than a product photo is taken in: the cloud never sees it, the next request is answered", async () => {
  const sent = seen.length, send = (mb: number) => fetch(`${pcUrl}/storage/v1/object/x`, { method: "POST", body: new Uint8Array(mb * 1024 * 1024) });
  assert.equal((await send(3)).status, 413, "told so, never a broken connection");
  assert.equal(seen.length, sent);
  assert.equal((await send(1)).status, 200, "a photo goes on");
});

// before, the rest of a request too large was read and dropped until it ended, up to 5 minutes
test("an upload that never ends: answered too large, then its connection is closed; the cloud never sees it", async () => {
  const sent = seen.length;
  const { answer, closed } = await endlessUpload(Number(new URL(pcUrl).port), "/rest/v1/rpc/send_order");
  assert.match(answer, /^HTTP\/1.1 413 /, "told so");
  assert.ok(closed, "the connection is closed, not read for minutes");
  assert.equal(seen.length, sent);
  assert.equal((await fetch(`${pcUrl}/rest/v1/place`)).status, 200, "the next one is answered");
});

test("one business per PC: another link name's staff login is a wrong login, never sent", async () => {
  const before = seen.length;
  const r = await fetch(`${pcUrl}/functions/v1/staff-login`, { method: "POST", body: JSON.stringify({ slug: "adam", username: "x", password: "y" }) });
  assert.equal(r.status, 401);
  assert.equal((await r.json()).code, "WRONG_LOGIN");
  assert.equal(seen.length, before, "the cloud never saw it");
  await fetch(`${pcUrl}/functions/v1/staff-login`, { method: "POST", body: JSON.stringify({ slug: "Riva", username: "x", password: "y" }) });
  assert.equal(seen.length, before + 1, "its own business goes on");
});

test("no internet: CLOUD_UNREACHABLE", async () => {
  const off = createServer((req, res) => void passOn(req, res, { cloudUrl: "http://127.0.0.1:9", cloudKey: "k", slug: "riva" }));
  await new Promise<void>((r) => off.listen(0, "127.0.0.1", r));
  const r = await fetch(`http://127.0.0.1:${(off.address() as { port: number }).port}/rest/v1/place`);
  off.closeAllConnections(); off.close();
  assert.equal(r.status, 502);
  assert.equal((await r.json()).code, "CLOUD_UNREACHABLE");
});

test("a login from before the move back to the cloud: LOGIN_AGAIN here, never sent; the cloud's own login goes on", async () => {
  const key = "k".repeat(64), at = Math.floor(Date.now() / 1000);
  const handler = createHandler({ key, appDir: "", identity: () => ({ slug: "riva", type: "restaurant", ready: true, mode: "cloud" }),
    cloud: { url: cloudUrl, key: "sb_publishable_x", verify: () => null } } as unknown as Parameters<typeof createHandler>[0]);
  const moved = createServer(handler);
  await new Promise<void>((r) => moved.listen(0, "127.0.0.1", r));
  const ask = (token: string) => fetch(`http://127.0.0.1:${(moved.address() as { port: number }).port}/rest/v1/place`, { headers: { authorization: `Bearer ${token}` } });
  const sent = seen.length;
  const old = await ask(await signJwt({ sub: "1", role: "authenticated", id_business: 1, id_staff: 2, iat: at, exp: at + 3600 }, key));
  assert.equal(old.status, 401);
  assert.equal(JSON.parse((await old.json()).details).code, "LOGIN_AGAIN", "the app signs out and shows the login");
  assert.equal(seen.length, sent);
  // before, one made with the clock 2 hours fast, or out of date, went to the cloud and showed "Something went wrong"
  for (const [iat, exp] of [[at + 7200, at + 7200 + 43_200], [at - 50_000, at - 50_000 + 43_200]]) {
    const r = await ask(await signJwt({ sub: "1", role: "authenticated", id_business: 1, id_staff: 2, iat, exp }, key));
    assert.equal(JSON.parse((await r.json()).details).code, "LOGIN_AGAIN", `made at ${iat - at} s: log in again`);
  }
  assert.equal(seen.length, sent, "and never sent");
  assert.equal((await ask(await signJwt({ sub: "1", role: "authenticated", id_business: 1, id_staff: 2, iat: at, exp: at + 3600 }, "another key"))).status, 200,
    "another key's login is not this PC's: the cloud answers it");
  assert.equal((await ask("cloud.staff.jwt")).status, 200);
  moved.closeAllConnections(); moved.close();
});

test("cloud mode: no app order waits for this PC, so there are no messages about them (its own copy is empty or old)", async () => {
  const at = Math.floor(Date.now() / 1000), key = "k".repeat(64);
  const pcInCloudMode = createServer(createHandler({ key, appDir: "", identity: () => ({ slug: "riva", type: "restaurant", ready: true, mode: "cloud" }),
    staffNow: async () => ({ active: true, may: true }),   // the cloud knows this person (staff-now.ts; really asked in server.int.test.ts)
    orders: { conflicts: async () => { throw new Error("read from this PC's own copy"); } } } as unknown as Parameters<typeof createHandler>[0]));
  await new Promise<void>((r) => pcInCloudMode.listen(0, "127.0.0.1", r));
  const r = await fetch(`http://127.0.0.1:${(pcInCloudMode.address() as { port: number }).port}/orders/v1/conflicts`,
    { headers: { authorization: `Bearer ${await signJwt({ sub: "1", role: "authenticated", id_business: 1, id_staff: 2, iat: at, exp: at + 3600 }, key)}` } });
  assert.deepEqual([r.status, await r.json()], [200, []]);
  pcInCloudMode.closeAllConnections(); pcInCloudMode.close();
});
