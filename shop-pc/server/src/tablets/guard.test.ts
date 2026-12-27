// shop-pc/server/src/tablets/guard.test.ts — NOTHING STOPS THE PROGRAM (CLAUDE.md section 9): garbage sent to every door of the shop
// PC (requests, opening a live connection, its messages, the shut emergency door, a login with empty parts) is refused and
// the program still answers the next tablet. Guard: every door opened anywhere in the program goes through guarded().
import { test } from "node:test";
import assert from "node:assert/strict";
import { createServer, get, type Server } from "node:http";
import { connect, type AddressInfo } from "node:net";
import { readdirSync, readFileSync } from "node:fs";
import WebSocket from "ws";
import { cutUnread, dropRequest, dropSocket, failed, guarded, jobFailed, pathOf, reportTo } from "./guard.ts";
import { endlessUpload } from "../tests/endless-upload.ts";
import { CloudError } from "../cloud/cloud.ts";
import { DatabaseAway } from "../database/db.ts";
import { createHandler } from "./server.ts";
import { createLive } from "./live.ts";
import { startEmergency } from "../network/emergency.ts";
import { createCloudVerifier, signJwt, verifyJwt } from "./jwt.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";

const KEY = "guard-test-key-".padEnd(48, "g");
const b64 = (v: string) => Buffer.from(v).toString("base64url");
/** Logins no real tablet sends: parts that are empty, not an object, or not even text. */
const PASSES = ["", ".", "..", "x.y.z", ...["null", "1", '"x"', "[]", "true", "{}", '{"alg":"HS256"}', '{"alg":"ES256","kid":"k"}', '{"alg":null}']
  .flatMap((h) => ["null", "1", "[]", "{}"].map((b) => `${b64(h)}.${b64(b)}.y`))];
const ADDRESSES = ["//", "///", "http://", "//[", "/%", "/%00", "/rest/v1/%E0%A4%A", "/rest/v1/", "/rest/v1/rpc/", "/storage/v1/object/public/products/%", "*", "/setup/v1/x", "/functions/v1/staff-login", "/realtime/v1/websocket"];

const port = async (s: Server) => { await new Promise<void>((r) => s.listen(0, "127.0.0.1", r)); return (s.address() as AddressInfo).port; };
/** Sends these bytes as they are; what came back, or "" when the PC just closed. */
const raw = (p: number, text: string) => new Promise<string>((resolve) => {
  let got = "";
  const s = connect(p, "127.0.0.1", () => s.write(text));
  s.setTimeout(300, () => s.destroy());
  s.on("data", (d) => { got += d; }).on("error", () => undefined).on("close", () => resolve(got));
});
const status = (p: number, path: string) => new Promise<number>((resolve, reject) => {
  get({ host: "127.0.0.1", port: p, path }, (r) => { r.resume(); resolve(r.statusCode!); }).on("error", reject);
});

test("a login with empty or odd parts is only refused, at both checks", async () => {
  const now = Math.floor(Date.now() / 1000);
  const cloud = createCloudVerifier("http://cloud.test", () => 1, async () => ({ keys: [] }));
  for (const p of PASSES) {
    assert.equal(verifyJwt(p, KEY, now), null, p);
    assert.equal(cloud.verify(p, now), null, p);
  }
  assert.ok(verifyJwt(await signJwt(claimsFor(1, 1000, now, "s"), KEY), KEY, now), "a real one is taken");
});

test("garbage at every door: each is refused, and the program still answers a real tablet", async () => {
  const live = createLive({ key: KEY, verify: (t, n) => createCloudVerifier("http://cloud.test", () => 1, async () => ({ keys: [] })).verify(t, n) });
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: KEY, appDir: "/nonexistent", identity: () => ({ slug: "riva", type: "restaurant", ready: true }) });
  const server = createServer(guarded("a request", handler, dropRequest));
  server.on("upgrade", guarded("a live connection", live.upgrade, dropSocket));
  const p = await port(server);
  // a port for the door, so it can be opened by startEmergency itself, as in the shop
  const spare = createServer(); const doorPort = await port(spare); await new Promise((r) => spare.close(r));
  const door = startEmergency({ slug: "riva", port: doorPort, mdns: false, address: () => "127.0.0.1", log: () => undefined, works: async () => true,
    handler, upgrade: live.upgrade });
  await door.look();
  for (let i = 0; i < 50 && !(await status(doorPort, "/").catch(() => 0)); i++) await new Promise((r) => setTimeout(r, 20));
  assert.equal(await status(doorPort, "/"), 302, "a normal day: the door is shut");

  const upgrade = "Connection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n";
  for (const at of [p, doorPort]) for (const path of ADDRESSES) for (const method of ["GET", "POST", "PUT"])
    for (const extra of ["", "Authorization: Bearer bnVsbA.bnVsbA.y\r\n", upgrade])
      void raw(at, `${method} ${path} HTTP/1.1\r\nHost: x\r\n${extra}Content-Length: 1\r\n\r\n{`);
  await raw(p, "\x00\x01garbage\r\n\r\n");
  assert.match(await raw(p, "GET // HTTP/1.1\r\nHost: x\r\n\r\n"), /^HTTP\/1.1 400 [\s\S]*PGRST100/, "a broken address has its own code, never UNKNOWN");

  const url = `ws://127.0.0.1:${p}/realtime/v1/websocket?vsn=2.0.0`;
  const bad = new WebSocket(url);
  await new Promise((r) => bad.on("open", r));
  bad.on("error", () => undefined);
  for (const m of ["", "null", "1", "[]", "{}", "[1,2,3,4,5]", '[null,null,null,null,null]', '["1","1","t","phx_join",null]', '["1","1","t","phx_join",[]]',
    '["1","1","t","phx_join",{"config":1}]', '["1","1","t","phx_join",{"config":{"postgres_changes":[null,1,{}]}}]', '["1","1","__proto__","phx_leave",{}]',
    ...PASSES.flatMap((t) => [JSON.stringify(["1", "1", "t", "phx_join", { access_token: t }]), JSON.stringify(["1", "1", "t", "access_token", { access_token: t }])])]) bad.send(m);
  bad.send(Buffer.from([0, 255, 1]));
  await new Promise((r) => setTimeout(r, 400));

  const tablet = new WebSocket(url);
  await new Promise((r) => tablet.on("open", r));
  const answer = new Promise<string>((r) => tablet.once("message", (d) => r(d.toString())));
  tablet.send(JSON.stringify(["1", "1", "realtime:bills", "phx_join", { access_token: await signJwt(claimsFor(1, 1000, Math.floor(Date.now() / 1000), "s"), KEY),
    config: { postgres_changes: [{ event: "*", schema: "public", table: "reservation" }] } }]));
  assert.match(await answer, /"status":"ok"/, "a real tablet still joins");
  assert.equal(await status(doorPort, "/"), 302, "the shut door still sends staff to the normal address");
  bad.terminate(); tablet.terminate(); live.close(); await door.stop();
  server.close(); server.closeAllConnections();
});

// before, only a body the PC read was cut after 8 MB more: one answered without being read ("log in", an unknown function, another
// site's page) was read and thrown away by Node for 5 minutes. Example: a never-ending upload to send_order with no login
test("an upload still coming after its answer is cut, also when nobody read it, at the PC and at the emergency door", async (t) => {
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: KEY, appDir: "/nonexistent", identity: () => ({ slug: "riva", type: "restaurant", ready: true }) });
  const server = createServer(guarded("a request", cutUnread(handler), dropRequest));
  const p = await port(server);
  t.after(() => { server.close(); server.closeAllConnections(); });
  for (const path of ["/rest/v1/rpc/send_order", "/rest/v1/rpc/no_such_function", "/setup/v1/check", "/nothing/here"]) {
    const { answer, closed } = await endlessUpload(p, path);
    assert.match(answer, /^HTTP\/1.1 \d\d\d /, `${path}: answered`);
    assert.ok(closed, `${path}: the connection is closed, not read for minutes`);
  }
  assert.equal(await status(p, "/rest/v1/rpc/send_order"), 401, "the next one is answered");
  const spare = createServer(); const doorPort = await port(spare); await new Promise((r) => spare.close(r));
  const door = startEmergency({ slug: "riva", port: doorPort, mdns: false, address: () => "127.0.0.1", log: () => undefined, works: async () => true,
    handler, upgrade: () => undefined });
  t.after(() => door.stop());
  await door.look();
  for (let i = 0; i < 50 && !(await status(doorPort, "/").catch(() => 0)); i++) await new Promise((r) => setTimeout(r, 20));
  const shut = await endlessUpload(doorPort, "/rest/v1/rpc/send_order");
  assert.match(shut.answer, /^HTTP\/1.1 403 [\s\S]*EMERGENCY_CLOSED/, "the shut door answers");
  assert.ok(shut.closed, "and cuts the upload");
});

test("a failure nobody foresaw: only that caller is refused, and the developer is told once, not once per try", async () => {
  const told: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${e.message}`); return true; });
  const refused: number[] = [];
  const f = guarded("a test door", (n: number) => { if (n === 1) throw new Error("now"); return Promise.reject(new Error("later")); }, (n) => { refused.push(n); throw new Error("already gone"); });
  f(1); f(1); f(2);
  await new Promise((r) => setTimeout(r, 10));
  assert.deepEqual(refused, [1, 1, 2]);
  assert.deepEqual(told, ["a test door: now", "a test door: later"]);
  reportTo(async () => { throw new Error("the database is away"); });
  failed("a test job", "not even an Error");
  await new Promise((r) => setTimeout(r, 10));
  reportTo(null);
  assert.equal(pathOf({ url: "//" } as never), null);
  assert.equal(pathOf({ url: "/a?b" } as never), "/a");
});

// before, every failure was a line in a file on the shop's computer, and a request's was only that (owner, 2026-12-03)
test("a failure goes to the error log and not to this PC's text log; a database that is away gets it once it answers, with its moment", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout", "Date"], now: 1_800_000_000_000 });
  // only the program's own lines count: Node.js itself may write its own warnings there (Node 22 says MockTimers is
  // experimental through console.error), and the test passed on one Node.js version only
  const said = t.mock.method(console, "error", () => undefined);
  const lines = () => said.mock.calls.filter((c) => !String(c.arguments[0]).startsWith("(node:")).length;
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  const log: string[] = [];
  let answer: () => boolean = () => true;
  reportTo(async (what, e, at) => { const ok = answer(); if (ok) log.push(`${what}: ${e.message} ${at.getTime() - 1_800_000_000_000}`); return ok; });
  failed("a request", new Error("the disk")); await settled();
  assert.deepEqual([log, lines()], [["a request: the disk 0"], 0], "in the error log, nothing in the text log");
  answer = () => false;
  failed("a job", new Error("too early")); await settled();
  assert.equal(lines(), 1, "no business known yet: the text log is all there is");
  answer = () => { throw new DatabaseAway(new Error("connect ECONNREFUSED")); };
  t.mock.timers.tick(1_000);
  failed("a request", new Error("one")); failed("a request", new Error("two")); await settled();
  t.mock.timers.tick(30_000); await settled();
  assert.equal(log.length, 1, "still away");
  answer = () => true;
  t.mock.timers.tick(30_000); await settled();
  assert.deepEqual(log.slice(1), ["a request: one 1000", "a request: two 1000"], "each once, with the moment it happened");
  t.mock.timers.tick(120_000); await settled();
  assert.equal(log.length, 3, "and never again");
  answer = () => { throw new Error("the log refuses it"); };
  failed("a request", new Error("three")); await settled();
  answer = () => true;
  t.mock.timers.tick(60_000); await settled();
  assert.equal(log.length, 3, "a row the log itself refuses is not tried for ever");
  reportTo(null);
});

// before, the sync, the photos, the printing and the app orders said their failures only to a text file on the shop's computer
test("a background job's failure reaches the developer, unless it only waits for the internet, a move or a payment", async () => {
  const told: string[] = [], said: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${e.message}`); return true; });
  const say = (m: string) => { said.push(m); };
  for (const code of ["CLOUD_UNREACHABLE", "CLOUD_LOGIN_REFUSED", "SERVER_REPLACED", "SUBSCRIPTION_EXPIRED"]) jobFailed(say, "a photo", new CloudError(code, 502));
  jobFailed(say, "printing", Object.assign(new Error("locked"), { code: "23514", detail: '{"code":"SYNC_LOCKDOWN"}' }));   // the database's own refusal
  // the cloud does not freeze for the copy while a customer is paying online (0307): the copy asks again in 15 seconds
  jobFailed(say, "the first copy of the business", new CloudError("PAYMENTS_IN_PROGRESS", 400));
  assert.deepEqual([told, said.length], [[], 6], "each only said here");
  jobFailed(say, "a photo", new CloudError("UNKNOWN", 400, "new row violates row-level security policy"));
  jobFailed(say, "printing", Object.assign(new Error("function does not exist"), { code: "42883" }));
  jobFailed(say, "the photos", "not even an Error");
  for (const job of ["the photos", "printing", "the sync"]) jobFailed(say, job, new DatabaseAway(new Error("connect ECONNREFUSED")));
  await new Promise((r) => setTimeout(r, 10));
  reportTo(null);
  assert.deepEqual(told, ["a photo: new row violates row-level security policy", "printing: function does not exist", "the photos: not even an Error",
    "a background job: connect ECONNREFUSED"], "each once; a database that restarts is one line, whichever jobs met it");
  assert.equal(said.length, 6);
});

// the rule that keeps itself: a failure said only to this PC's text log refuses the commit
test("no background job says a failure only to this PC's text log", () => {
  const ALLOWED = [/did not take the ticket/,   // a printer off or out of paper: staff see "Printer problem" (PRINT TICKET RULE)
    /copy failed \(/, /change history copy: again/];   // the next line tells the developer, or the setup page has its own words
  const bad: string[] = [];
  for (const f of ["cloud/sync", "cloud/orders", "printing/print", "cloud/photos", "cloud/bill-requests", "database/hourly", "cloud/logs", "start/lifecycle"]) {
    readFileSync(new URL(`../${f}.ts`, import.meta.url), "utf8").split("\n").forEach((line, i) => {
      if (/\b(say|console\.\w+)\(.*\(?\b[ex]\b( as Error\))?\.message/.test(line) && !line.includes("jobFailed(") && !line.includes("lost the database connection") && !ALLOWED.some((a) => a.test(line))) bad.push(`${f}.ts:${i + 1}`);
    });
  }
  assert.deepEqual(bad, [], "use jobFailed(say, what, e)");
});

// the rule that keeps itself: a door opened without guarded() refuses the commit
test("every door of the program goes through guarded()", () => {
  const dir = new URL("../", import.meta.url);   // the whole program, every folder
  const SAFE = new Set(["error", "close", "end", "data", "finish", "connect", "listening", "SIGINT", "SIGTERM", "unhandledRejection",
    "acquire", "release"]);   // nothing from outside is read there, or it is inside a promise (acquire/release: the pool's own count, db.ts)
  const bad: string[] = [];
  for (const f of readdirSync(dir, { recursive: true, encoding: "utf8" }).filter((x) => x.endsWith(".ts") && !x.endsWith(".test.ts"))) {
    const src = readFileSync(new URL(f, dir), "utf8");
    src.split("\n").forEach((line, i) => {
      if (/^\s*(\/\/|\*|\/\*|import )/.test(line) || line.includes("guarded(")) return;
      const named = (name?: string) => !!name && src.includes(`const ${name} = guarded(`);
      const event = /\.(?:on|once)\("([^"]+)",\s*(\w+)?/.exec(line);
      if (event && !SAFE.has(event[1]) && !named(event[2])) bad.push(`${f}:${i + 1} ${event[1]}`);
      if (/\bcreate(Https)?Server\(/.test(line)) bad.push(`${f}:${i + 1} a server`);
    });
    // a request door also cuts an upload nobody reads (cutUnread): without it Node reads it for 5 minutes
    src.split("\n").forEach((line, i) => {
      if (/\bcreate(Https)?Server\(/.test(line) && !line.includes("cutUnread(")) bad.push(`${f}:${i + 1} a request door without cutUnread()`);
    });
  }
  assert.deepEqual(bad, [], "open it with guarded() (guard.ts)");
  assert.match(readFileSync(new URL("main.ts", dir), "utf8"), /process\.on\("unhandledRejection"/, "a background job that fails is logged, never the end of the program");
});

// renamed before its bytes are on the disk, a file can be empty under its real name after a power cut: an empty photo the PC
// believes it has, an empty certificate key
test("a file that is written and then renamed is forced to the disk first", () => {
  const bad: string[] = [];
  let seen = 0;
  for (const dir of [new URL("../", import.meta.url), new URL("../../../installer/", import.meta.url)]) {
    for (const f of readdirSync(dir, { recursive: true, encoding: "utf8" }).filter((x) => /\.(ts|mjs)$/.test(x) && !x.includes(".test."))) {
      const src = readFileSync(new URL(f, dir), "utf8");
      for (const m of src.matchAll(/renameSync\(/g)) {
        const write = src.lastIndexOf("writeFileSync(", m.index);
        if (write < 0) continue;   // it names something unpacked, not a file it wrote
        seen++;
        if (!src.slice(write, m.index).includes("flush: true")) bad.push(f);
      }
    }
  }
  assert.ok(seen >= 6, `${seen} places looked at`);
  assert.deepEqual(bad, [], "writeFileSync(…, { flush: true }) before renameSync");
});
