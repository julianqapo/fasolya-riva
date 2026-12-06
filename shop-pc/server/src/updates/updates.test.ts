// shop-pc/server/src/updates/updates.test.ts — the shop PC's updates (updates.ts) against a pretend release site: a new version is
// downloaded, checked and unpacked beside the running one, and then waits for a person at any hour (owner, 2026-12-03); Update
// now installs it; a list that is not signed, or a package that is not the listed one, installs nothing; a withdrawn version is
// told and goes back with the same tap; a version that would not start is skipped for a day; downloads nobody installed do not
// pile up; a slow download goes on while anything arrives; a full disk or files an antivirus holds are told as what they are. The Node.js a version names is fetched with it, once, and checked like the package.
import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, sign } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import fsp from "node:fs/promises";
import { syncBuiltinESMExports } from "node:module";
import { createServer as createHttp, type ServerResponse } from "node:http";
import type { AddressInfo } from "node:net";
import { Readable } from "node:stream";
import { createHandler } from "../tablets/server.ts";
import { sha256, type ReleaseList } from "./releases.ts";
import { markWorks, startUpdates } from "./updates.ts";

const keys = generateKeyPairSync("ed25519");
const pub = keys.publicKey.export({ type: "spki", format: "pem" }).toString();

/** A release site in memory: a package for 1.1.0 (a version folder with main.ts), the list and its signature. */
function site(dir: string, opts: { withdrawn?: string; oldThere?: boolean; signWith?: typeof keys.privateKey; tamper?: boolean; node?: "listed" | "missing" | "tampered" } = {}) {
  const src = join(dir, "pkg");
  mkdirSync(join(src, "shop-pc", "server", "src"), { recursive: true });
  writeFileSync(join(src, "shop-pc", "server", "src", "main.ts"), "// 1.1.0\n");
  writeFileSync(join(src, "runtime.json"), JSON.stringify({ node: "24.30.0" }));
  execFileSync("tar", ["--format=pax", "-czf", join(dir, "p.tgz"), "-C", src, "."]);
  const pkg = readFileSync(join(dir, "p.tgz"));
  const file = { name: "fasolya-shop-pc-1.1.0-linux-x64.tar.gz", size: pkg.length, sha256: sha256(pkg) };
  // the Node.js piece: one executable file
  mkdirSync(join(dir, "rt"));
  writeFileSync(join(dir, "rt", "node"), "#!/bin/sh\n", { mode: 0o755 });
  execFileSync("tar", ["--format=pax", "-czf", join(dir, "n.tgz"), "-C", join(dir, "rt"), "."]);
  const nodePkg = readFileSync(join(dir, "n.tgz"));
  const nodeFile = { version: "24.30.0", name: "fasolya-node-24.30.0-linux-x64.tar.gz", size: nodePkg.length, sha256: sha256(nodePkg) };
  const list: ReleaseList = { releases: [
    { version: "1.0.0", date: "2026-12-01", files: { "linux-x64": { ...file, name: opts.oldThere ? file.name : "old.tar.gz" } }, withdrawn: opts.withdrawn === "1.0.0",
      ...(opts.oldThere ? { runtime: { "linux-x64": { node: nodeFile } } } : {}) },
    { version: "1.1.0", date: "2026-12-02", files: { "linux-x64": file }, withdrawn: opts.withdrawn === "1.1.0",
      ...(opts.node === "missing" ? {} : { runtime: { "linux-x64": { node: nodeFile } } }) },
  ] };
  const bytes = Buffer.from(JSON.stringify(list));
  const flip = (b: Buffer) => Buffer.from(b.map((x, i) => (i === 20 ? x ^ 0xff : x)));   // one byte changed, the same size
  const files: Record<string, Buffer> = { "releases.json": bytes, "releases.json.sig": sign(null, bytes, opts.signWith ?? keys.privateKey),
    [file.name]: opts.tamper ? flip(pkg) : pkg, [nodeFile.name]: opts.node === "tampered" ? flip(nodePkg) : nodePkg };
  const asked: string[] = [];
  const state = { asked, offline: false, fakeFetch: null as unknown as typeof fetch };
  state.fakeFetch = (async (url: string) => {
    if (state.offline) throw new TypeError("fetch failed");   // no internet
    const name = String(url).split("/").pop()!;
    asked.push(name);
    return files[name] ? new Response(new Uint8Array(files[name])) : new Response("no", { status: 404 });
  }) as unknown as typeof fetch;
  return state;
}

function setup(o: Parameters<typeof site>[1] = {}, version = "1.0.0", clock = new Date("2026-12-10T12:00:00Z"), more: Partial<Parameters<typeof startUpdates>[0]> = {}) {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-upd-"));
  mkdirSync(join(dir, "versions"), { recursive: true });
  const s = site(dir, o);
  let restarted = 0;
  const now = { t: clock };
  const fixes = { last: null as { at: number; ok: boolean } | null };
  const u = startUpdates({ dataDir: dir, version, platform: "linux-x64", releasesUrl: "https://cloud/releases/", publicKey: pub,
    runtimeDir: join(dir, "runtime"), postgresFixes: { last: () => fixes.last },
    restart: () => { restarted++; }, fetch: s.fakeFetch, now: () => now.t, log: () => undefined, ...more });
  return { dir, u, now, restarted: () => restarted, site: s, fixes };
}

test("a new version: downloaded, checked, unpacked beside the running one, installed only by Update now", async () => {
  const t = setup();
  try {
    await t.u.check();
    const s = t.u.status();
    assert.deepEqual(s.available, { version: "1.1.0", ready: true, back: false });
    assert.equal(s.problem, null);
    assert.ok(existsSync(join(t.dir, "versions", "1.1.0", "shop-pc", "server", "src", "main.ts")), "unpacked beside");
    const node = join(t.dir, "runtime", "node-24.30.0", "node");
    assert.ok(existsSync(node), "the Node.js it names, fetched with it");
    assert.ok(statSync(node).mode & 0o100, "and it can run");
    assert.equal(existsSync(join(t.dir, "versions", "next")), false, "nothing installed yet");
    assert.equal(t.restarted(), 0);
    await t.u.check();
    assert.equal(t.site.asked.filter((a) => a.startsWith("fasolya-shop-pc")).length, 1, "downloaded once");
    assert.equal(t.site.asked.filter((a) => a.startsWith("fasolya-node")).length, 1, "its Node.js once");
    assert.equal(t.u.updateNow(), true, "Update now");
    assert.equal(readFileSync(join(t.dir, "versions", "next"), "utf8"), "1.1.0", "the launcher is told which one");
    assert.equal(t.restarted(), 1, "the program stops (after its printing) so the launcher starts it");
    assert.equal(t.u.updateNow(), false, "a second tap starts nothing more");
    assert.equal(t.restarted(), 1);
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("refused: a list signed with another key, a package that is not the listed one; nothing installed", async () => {
  for (const [o, code] of [[{ signWith: generateKeyPairSync("ed25519").privateKey }, "UPDATE_BAD_SIGNATURE"], [{ tamper: true }, "UPDATE_BAD_PACKAGE"]] as const) {
    const t = setup(o);
    try {
      await t.u.check();
      assert.equal(t.u.status().problem, code);
      assert.notEqual(t.u.status().available?.ready, true, "never offered as ready");
      assert.equal(existsSync(join(t.dir, "versions", "1.1.0")), false, "not unpacked");
      assert.equal(t.u.updateNow(), false, "Update now installs nothing");
      assert.equal(t.restarted(), 0);
    } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
  }
});

/** The system's own failure of one file call, e.g. ENOSPC: no space left on the device. */
const fails = (code: string, syscall: string) => Object.assign(new Error(`${code}: ${syscall}`), { code, syscall });

// before: a full disk was called a damaged package (Riva waited for Fasolya, while deleting old videos would have solved it), and
// the same file was downloaded again every hour
test("a full disk: told as such and nothing downloaded; once there is room it downloads by itself", async () => {
  let free = 20 * 1024 * 1024;
  const t = setup({}, undefined, undefined, { free: async () => free });
  try {
    // a half from a download the power cut off: it goes first, so it is not what fills the disk
    mkdirSync(join(t.dir, "versions", "1.1.0.part"));
    await t.u.check();
    assert.equal(t.u.status().problem, "UPDATE_DISK_FULL");
    assert.equal(t.u.status().available?.ready, false);
    assert.deepEqual(t.site.asked.filter((a) => a.endsWith(".tar.gz")), [], "no download for nothing");
    assert.deepEqual(readdirSync(join(t.dir, "versions")), []);
    free = 600 * 1024 * 1024;
    await t.u.check();
    assert.deepEqual([t.u.status().problem, t.u.status().available?.ready], [null, true]);
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("the disk fills, or the files are refused, while unpacking: each with its own code, and no half is left behind", async (tt) => {
  for (const [sys, code] of [["ENOSPC", "UPDATE_DISK_FULL"], ["EDQUOT", "UPDATE_DISK_FULL"], ["EIO", "UPDATE_NOT_SAVED"], ["EACCES", "UPDATE_NOT_SAVED"]]) {
    const t = setup();
    const m = tt.mock.method(fsp, "writeFile", async () => { throw fails(sys, "write"); });
    syncBuiltinESMExports();
    try {
      await t.u.check();
      assert.equal(t.u.status().problem, code, sys);
      assert.deepEqual(readdirSync(join(t.dir, "versions")), [], `${sys}: the half is taken away`);
    } finally { m.mock.restore(); syncBuiltinESMExports(); t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
  }
});

// before: the rename was tried once, so Settings showed "Something went wrong" (EPERM) and the package came again every hour
test("an antivirus holds the new files: waited for, up to a minute; held for good, the owner is told why", async (tt) => {
  const real = fsp.rename;
  for (const held of [3, Infinity]) {
    let tries = 0, waited = 0;
    const t = setup({}, undefined, undefined, { wait: async (ms) => { waited += ms; } });
    const m = tt.mock.method(fsp, "rename", async (a: string, b: string) => { if (++tries <= held) throw fails("EPERM", "rename"); await real(a, b); });
    syncBuiltinESMExports();
    try {
      await t.u.check();
      if (held === 3) {
        assert.deepEqual([t.u.status().problem, t.u.status().available?.ready, waited], [null, true, 3000]);
        assert.equal(t.site.asked.filter((a) => a.startsWith("fasolya-shop-pc")).length, 1, "downloaded once");
      } else {
        assert.deepEqual([t.u.status().problem, t.u.status().available?.ready, waited], ["UPDATE_NOT_SAVED", false, 60_000]);
        assert.deepEqual(readdirSync(join(t.dir, "versions")), [], "no half is left behind");
      }
    } finally { m.mock.restore(); syncBuiltinESMExports(); t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
  }
});

test("Update now when its note cannot be saved: refused with the reason, the program goes on, and the next tap works", async () => {
  const t = setup();
  try {
    await t.u.check();
    mkdirSync(join(t.dir, "versions", "next"));   // a folder in the note's place: the note cannot be written
    assert.equal(t.u.updateNow(), false);
    assert.deepEqual([t.u.status().problem, t.restarted()], ["UPDATE_NOT_SAVED", 0]);
    rmSync(join(t.dir, "versions", "next"), { recursive: true });
    assert.equal(t.u.updateNow(), true);
    assert.equal(t.restarted(), 1);
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

// a real HTTP server sends the package piece by piece; the clock is moved by the test
test("slow internet: a download that keeps moving may take as long as it needs; silent for a minute, cut off or endless, it is given up with a reason", async (tt) => {
  const t = setup();
  let pkg: ServerResponse | null = null;
  const server = createHttp((req, res) => void (async () => {
    const r = await t.site.fakeFetch(`https://cloud${req.url}`);
    if (req.url!.includes("shop-pc")) { res.writeHead(200); res.flushHeaders(); pkg = res; return; }
    res.end(Buffer.from(await r.arrayBuffer()));
  })());
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const settled = async () => { const end = Date.now() + 40; while (Date.now() < end) await new Promise((r) => setImmediate(r)); };
  const u = startUpdates({ dataDir: t.dir, version: "1.0.0", platform: "linux-x64", publicKey: pub, runtimeDir: join(t.dir, "runtime"), restart: () => undefined,
    log: () => undefined, releasesUrl: `http://127.0.0.1:${(server.address() as AddressInfo).port}/releases` });
  const begin = async () => { pkg = null; const done = u.check(); for (let i = 0; i < 50 && !pkg; i++) await settled(); assert.ok(pkg, "the download began"); return { done, res: pkg as ServerResponse }; };
  const bytes = readFileSync(join(t.dir, "p.tgz"));
  const version = join(t.dir, "versions", "1.1.0");
  tt.mock.timers.enable({ apis: ["setTimeout"] });
  try {
    for (const [what, how, code] of [
      ["silent for a minute", (res: ServerResponse) => { res.write(bytes.subarray(0, 50)); }, "CLOUD_UNREACHABLE"],
      ["cut off halfway", (res: ServerResponse) => { res.write(bytes.subarray(0, 50)); setImmediate(() => res.destroy()); }, "CLOUD_UNREACHABLE"],
      ["longer than the list says", (res: ServerResponse) => { res.write(Buffer.concat([bytes, bytes])); }, "UPDATE_BAD_PACKAGE"],
    ] as const) {
      const { done, res } = await begin();
      how(res); await settled();
      tt.mock.timers.tick(60_000);
      await done;
      assert.equal(u.status().problem, code, what);
      assert.equal(u.status().available?.ready, false, what);
      assert.equal(existsSync(version), false, `${what}: nothing unpacked`);
      res.destroy();
    }
    const { done, res } = await begin();
    const step = Math.ceil(bytes.length / 20);
    for (let i = 0; i < 20; i++) { res.write(bytes.subarray(i * step, (i + 1) * step)); await settled(); tt.mock.timers.tick(50_000); await settled(); }   // almost 17 minutes
    res.end();
    await done;
    assert.deepEqual([u.status().problem, u.status().available?.ready], [null, true], "17 minutes, always moving: it is ready");
    assert.ok(existsSync(version));
  } finally {
    tt.mock.timers.reset();
    u.stop(); t.u.stop(); server.closeAllConnections(); server.close(); rmSync(t.dir, { recursive: true, force: true });
  }
});

test("nothing installs by itself: a whole week, every hour of it, 4 am included; the version stays ready, also without internet", async () => {
  const t = setup();
  try {
    await t.u.check();
    for (let h = 1; h <= 7 * 24; h++) {
      t.now.t = new Date(Date.parse("2026-12-10T12:00:00Z") + h * 3_600_000);
      t.site.offline = h % 2 === 0;
      await t.u.check();
      assert.equal(t.u.status().available?.ready, true, `ready at hour ${h}`);
    }
    assert.equal(t.restarted(), 0);
    assert.equal(existsSync(join(t.dir, "versions", "next")), false);
    assert.equal(t.u.updateNow(), true, "the owner chooses the moment, also with the internet down");
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("Update now with nothing downloaded yet is refused and downloads nothing: the PC never stops minutes later by itself", async () => {
  const t = setup();
  try {
    assert.equal(t.u.updateNow(), false);
    assert.deepEqual([t.site.asked, t.restarted()], [[], 0]);
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("a withdrawn version goes back only by a tap too; a version that would not start is skipped for a day", async () => {
  const back = setup({ withdrawn: "1.1.0", oldThere: true }, "1.1.0");
  try {
    await back.u.check();
    assert.deepEqual(back.u.status().available, { version: "1.0.0", ready: true, back: true });
    assert.equal(back.restarted(), 0, "told, not done");
    assert.equal(back.u.updateNow(), true);
    assert.equal(readFileSync(join(back.dir, "versions", "next"), "utf8"), "1.0.0");
  } finally { back.u.stop(); rmSync(back.dir, { recursive: true, force: true }); }
  const t = setup();
  try {
    writeFileSync(join(t.dir, "versions", "bad.json"), JSON.stringify({ "1.1.0": new Date("2026-12-10T08:00:00Z").getTime() }));
    await t.u.check();
    assert.equal(t.u.status().available, null, "skipped: it stopped at start this morning");
    t.now.t = new Date("2026-12-11T06:00:00Z");
    await t.u.check();
    assert.equal(t.u.status().available?.version, "1.1.0", "offered again a day later");
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("downloads nobody installed do not pile up; what runs, and what the launcher may go back to, stay", async () => {
  const t = setup();
  try {
    const v = (n: string) => join(t.dir, "versions", n);
    for (const n of ["0.9.0", "0.9.5", "1.0.0", "1.0.5", "1.0.6.part"]) mkdirSync(v(n));
    for (const [n, x] of [["current", "1.0.0"], ["works", "1.0.0"], ["previous", "0.9.0"]]) writeFileSync(v(n), x);
    await t.u.check();
    assert.deepEqual(["0.9.0", "0.9.5", "1.0.0", "1.0.5", "1.0.6.part", "1.1.0"].filter((n) => existsSync(v(n))), ["0.9.0", "1.0.0", "1.1.0"]);
    assert.ok(existsSync(v("current")) && existsSync(v("works")), "the notes stay");
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("the Node.js a version names: refused when the list lacks it or it is not the listed file; the version is not ready", async () => {
  for (const node of ["missing", "tampered"] as const) {
    const t = setup({ node });
    try {
      await t.u.check();
      assert.equal(t.u.status().problem, "UPDATE_BAD_PACKAGE", node);
      assert.equal(t.u.status().available?.ready, false, `${node}: nothing to install`);
      assert.equal(existsSync(join(t.dir, "runtime", "node-24.30.0")), false, `${node}: no Node.js kept`);
      assert.equal(t.u.updateNow(), false);
    } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
  }
});

test("PostgreSQL's last fixes failed: the owner sees it for two days; they are asked for only after a person's update", () => {
  const t = setup({}, "1.1.0", new Date("2026-12-10T12:00:00Z"));
  try {
    assert.equal(t.u.status().problem, null);
    t.fixes.last = { at: t.now.t.getTime(), ok: false };
    assert.equal(t.u.status().problem, "UPDATE_POSTGRES_FAILED");
    t.now.t = new Date("2026-12-12T13:00:00Z");
    assert.equal(t.u.status().problem, null, "not forever");
    const versions = join(t.dir, "versions");
    assert.equal(markWorks(versions, "1.0.0"), false, "a new install");
    assert.equal(markWorks(versions, "1.0.0"), false, "only restarted");
    assert.equal(markWorks(versions, "1.1.0"), true, "just updated: now");
    assert.equal(markWorks(versions, "1.1.0"), false, "and never again for it");
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("every screen is told of a version only once it is downloaded, and whether this one has a problem", async () => {
  const ask = (available: unknown) => new Promise((resolve) => {
    const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent", setup: { status: () => ({ stage: "ready" }) } as never,
      updates: { status: () => ({ version: "1.0.0", available, problem: null }) as never, updateNow: () => false }, identity: () => ({ slug: "riva", type: "restaurant", ready: true }) });
    const req = Object.assign(Readable.from([]), { method: "GET", url: "/setup/v1/status", headers: { host: "localhost:3400" }, socket: { remoteAddress: "127.0.0.1" } });
    const res = { writeHead: () => res, setHeader: () => res, end: (b: string) => resolve(JSON.parse(b).update) };
    void handler(req as never, res as never);
  });
  assert.equal(await ask(null), null);
  assert.equal(await ask({ version: "1.1.0", ready: false, back: false }), null, "still downloading");
  assert.deepEqual(await ask({ version: "1.1.0", ready: true, back: false }), { version: "1.1.0", back: false });
  assert.deepEqual(await ask({ version: "0.9.0", ready: true, back: true }), { version: "0.9.0", back: true });
});

// before: 403 for everybody, since nobody can log in on a PC that does not work yet, so a PC too old to copy the business
// (PC_OLDER) kept its downloaded version for good and the restaurant stood still
test("Update now on a PC that does not work yet: whoever sits at it, never from a tablet; once it works, only the owner", async () => {
  const ask = (method: string, path: string, from: string, ready: boolean, waits = true, problem: string | null = null) => new Promise<{ status: number; body: { code?: string; update_here?: boolean; update_problem?: string | null } }>((resolve) => {
    const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent", setup: { status: () => ({ stage: "preparing", problem: "PC_OLDER" }) } as never,
      updates: { status: () => ({ version: "1.0.0", available: null, problem }) as never, updateNow: () => waits && !!started.push(from) }, identity: () => ({ slug: "riva", type: "restaurant", ready }) });
    const req = Object.assign(Readable.from([]), { method, url: `/setup/v1/${path}`, headers: { host: "localhost:3400" }, socket: { remoteAddress: from } });
    let status = 0;
    const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: (b: string) => resolve({ status, body: JSON.parse(b) }) };
    void handler(req as never, res as never);
  });
  const started: string[] = [], PC = "127.0.0.1", TABLET = "192.168.1.50";
  assert.equal((await ask("POST", "update-now", PC, false)).status, 200);
  assert.deepEqual(started.splice(0), [PC], "installed, with no login");
  assert.equal((await ask("POST", "update-now", PC, false, false)).body.code, "NO_UPDATE", "none is ready");
  for (const [problem, code] of [["UPDATE_DISK_FULL", "UPDATE_DISK_FULL"], ["UPDATE_NOT_SAVED", "UPDATE_NOT_SAVED"], ["CLOUD_UNREACHABLE", "NO_UPDATE"]])
    assert.equal((await ask("POST", "update-now", PC, false, false, problem)).body.code, code, "why it cannot start");
  assert.equal((await ask("GET", "status", PC, false, true, "UPDATE_DISK_FULL")).body.update_problem, "UPDATE_DISK_FULL", "the setup page says why none comes");
  for (const [from, ready] of [[TABLET, false], [PC, true], [TABLET, true]] as const) {
    const a = await ask("POST", "update-now", from, ready);
    assert.ok([401, 403].includes(a.status), `${from}, ready ${ready}: ${a.status}`);
  }
  assert.deepEqual(started, [], "nothing installed by anyone else");
  assert.equal((await ask("GET", "status", PC, false)).body.update_here, true, "the setup page shows the button");
  assert.equal((await ask("GET", "status", PC, true)).body.update_here, false, "a working PC's setup page does not");
});

test("GUARD: nothing in the program installs or restarts by a clock: only the owner's Update now starts a version, and PostgreSQL's fixes follow it", () => {
  const here = new URL("../", import.meta.url), all = readdirSync(here, { recursive: true, encoding: "utf8" }).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts"));
  const uses = (word: RegExp) => all.flatMap((f) => readFileSync(new URL(f, here), "utf8").split("\n").filter((l) => word.test(l) && !/^\s*(\/\/|\*|\/\*)/.test(l)).map((l) => `${f}: ${l.trim()}`));
  assert.deepEqual(uses(/updateNow\(\)/).map((l) => l.split(":")[0]).sort(), ["tablets/server.ts", "updates/updates.ts"], "called in one place: the owner's request");
  assert.equal(uses(/versions, "next"\), target/).length, 1);
  assert.deepEqual(uses(/\.request\?\.\(\)/).length, 1);
  assert.match(uses(/\.request\?\.\(\)/)[0], /if \(markWorks\(/);
});
