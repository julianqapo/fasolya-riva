// shop-pc/server/src/updates.test.ts — the shop PC's updates (updates.ts) against a pretend release site: a new version is
// downloaded, checked and unpacked beside the running one, then installed at the next 4 am in the business's time zone
// (or at once on Update now); a list that is not signed, or a package that is not the listed one, installs nothing; a
// withdrawn version goes back at once; a version that would not start is skipped for a day. The Node.js a version names is
// fetched with it, once, and checked like the package; on Linux, PostgreSQL's fixes are asked for at 4:30.
import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, sign } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, statSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { sha256, type ReleaseList } from "./releases.ts";
import { hourIn, nextFourAm, startUpdates } from "./updates.ts";

const keys = generateKeyPairSync("ed25519");
const pub = keys.publicKey.export({ type: "spki", format: "pem" }).toString();

/** A release site in memory: a package for 1.1.0 (a version folder with main.ts), the list and its signature. */
function site(dir: string, opts: { withdrawn?: string; signWith?: typeof keys.privateKey; tamper?: boolean; node?: "listed" | "missing" | "tampered" } = {}) {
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
    { version: "1.0.0", date: "2026-12-01", files: { "linux-x64": { ...file, name: "old.tar.gz" } }, withdrawn: opts.withdrawn === "1.0.0" },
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

function setup(o: Parameters<typeof site>[1] = {}, version = "1.0.0", clock = new Date("2026-12-10T12:00:00Z")) {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-upd-"));
  mkdirSync(join(dir, "versions"), { recursive: true });
  const s = site(dir, o);
  let restarted = 0;
  const now = { t: clock };
  const fixes = { asked: 0, last: null as { at: number; ok: boolean } | null };
  const u = startUpdates({ dataDir: dir, version, platform: "linux-x64", releasesUrl: "https://cloud/releases/", publicKey: pub,
    runtimeDir: join(dir, "runtime"), postgresFixes: { request: () => { fixes.asked++; }, last: () => fixes.last },
    zone: async () => "Asia/Baghdad", restart: () => { restarted++; }, fetch: s.fakeFetch, now: () => now.t, log: () => undefined });
  return { dir, u, now, restarted: () => restarted, site: s, fixes };
}

test("the next 4 am in the business's time zone", () => {
  // Baghdad is UTC+3: 12:00 UTC is 15:00 there; the next 4:00 there is 01:00 UTC the next day
  assert.equal(nextFourAm(new Date("2026-12-10T12:00:00Z"), "Asia/Baghdad").toISOString(), "2026-12-11T01:00:00.000Z");
  assert.equal(nextFourAm(new Date("2026-12-10T00:30:00Z"), "Asia/Baghdad").toISOString(), "2026-12-10T01:00:00.000Z", "later the same night");
  assert.equal(hourIn(new Date("2026-12-10T01:00:00Z"), "Asia/Baghdad"), 4);
});

test("a new version: downloaded, checked, unpacked beside the running one, installed at 4 am, or now on Update now", async () => {
  const t = setup();
  try {
    await t.u.check();
    const s = t.u.status();
    assert.deepEqual(s.available, { version: "1.1.0", ready: true, back: false });
    assert.equal(s.installAt, "2026-12-11T01:00:00.000Z", "4 am in Baghdad");
    assert.equal(s.problem, null);
    assert.ok(existsSync(join(t.dir, "versions", "1.1.0", "shop-pc", "server", "src", "main.ts")), "unpacked beside");
    const node = join(t.dir, "runtime", "node-24.30.0", "node");
    assert.ok(existsSync(node), "the Node.js it names, fetched with it");
    assert.ok(statSync(node).mode & 0o100, "and it can run");
    assert.equal(existsSync(join(t.dir, "versions", "next")), false, "nothing installed before 4 am");
    assert.equal(t.restarted(), 0);
    await t.u.check();
    assert.equal(t.site.asked.filter((a) => a.startsWith("fasolya-shop-pc")).length, 1, "downloaded once");
    assert.equal(t.site.asked.filter((a) => a.startsWith("fasolya-node")).length, 1, "its Node.js once");
    assert.equal(await t.u.updateNow(), true, "Update now");
    assert.equal(readFileSync(join(t.dir, "versions", "next"), "utf8"), "1.1.0", "the launcher is told which one");
    assert.equal(t.restarted(), 1, "the program stops (after its printing) so the launcher starts it");
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("refused: a list signed with another key, a package that is not the listed one; nothing installed", async () => {
  for (const [o, code] of [[{ signWith: generateKeyPairSync("ed25519").privateKey }, "UPDATE_BAD_SIGNATURE"], [{ tamper: true }, "UPDATE_BAD_PACKAGE"]] as const) {
    const t = setup(o);
    try {
      await t.u.check();
      assert.equal(t.u.status().problem, code);
      assert.equal(t.u.status().installAt, null);
      assert.equal(existsSync(join(t.dir, "versions", "1.1.0")), false, "not unpacked");
      assert.equal(await t.u.updateNow(), false, "Update now installs nothing");
      assert.equal(t.restarted(), 0);
    } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
  }
});

test("a ready update keeps its 4 am: a check running over 4:00, or failing then, never moves it to the next day", async () => {
  for (const offline of [false, true]) {
    const t = setup();
    try {
      await t.u.check();
      assert.equal(t.u.status().installAt, "2026-12-11T01:00:00.000Z");
      t.now.t = new Date("2026-12-11T01:00:30Z");   // 4:00:30 in Baghdad: the hour's check runs before the minute's clock
      if (offline) t.site.offline = true;
      await t.u.check();
      assert.equal(t.u.status().installAt, "2026-12-11T01:00:00.000Z", offline ? "no internet: still tonight" : "still tonight");
      assert.equal(t.u.status().available?.ready, true, "and still ready");
      await t.u.tick();
      assert.equal(t.restarted(), 1, "installed at 4 am");
    } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
  }
});

test("a PC that slept through 4 am waits for the next one, never installing in the middle of the day", async () => {
  const t = setup();
  try {
    await t.u.check();
    t.now.t = new Date("2026-12-11T06:00:00Z");   // 9 am in Baghdad: the PC woke from sleep
    await t.u.tick();
    assert.equal(t.restarted(), 0, "not at 9 am");
    assert.equal(t.u.status().installAt, "2026-12-12T01:00:00.000Z", "the next 4 am");
    t.now.t = new Date("2026-12-12T01:00:00Z");
    await t.u.tick();
    assert.equal(t.restarted(), 1);
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("a withdrawn version goes back at once; a version that would not start is skipped for a day", async () => {
  const back = setup({ withdrawn: "1.1.0" }, "1.1.0");
  try {
    // 1.0.0 is "old.tar.gz", not on the pretend site: the list is enough to see where it goes and that it is at once
    await back.u.check();
    assert.equal(back.u.status().problem, "UPDATE_NOT_FOUND");
  } finally { back.u.stop(); rmSync(back.dir, { recursive: true, force: true }); }
  const t = setup();
  try {
    writeFileSync(join(t.dir, "versions", "bad.json"), JSON.stringify({ "1.1.0": new Date("2026-12-10T08:00:00Z").getTime() }));
    await t.u.check();
    assert.equal(t.u.status().available, null, "skipped: it stopped at start this morning");
    t.now.t = new Date("2026-12-11T06:00:00Z");
    await t.u.check();
    assert.equal(t.u.status().available?.version, "1.1.0", "tried again a day later");
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});

test("the Node.js a version names: refused when the list lacks it or it is not the listed file; the version is not ready", async () => {
  for (const node of ["missing", "tampered"] as const) {
    const t = setup({ node });
    try {
      await t.u.check();
      assert.equal(t.u.status().problem, "UPDATE_BAD_PACKAGE", node);
      assert.equal(t.u.status().installAt, null, `${node}: nothing to install`);
      assert.equal(existsSync(join(t.dir, "runtime", "node-24.30.0")), false, `${node}: no Node.js kept`);
      assert.equal(await t.u.updateNow(), false);
    } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
  }
});

test("Linux: PostgreSQL's fixes are asked for at 4:30 in the business's time zone, once a day; a failed night is shown for two days", async () => {
  const t = setup({}, "1.1.0", new Date("2026-12-10T12:00:00Z"));   // 15:00 in Baghdad
  try {
    await t.u.tick();                                                // learns the time: 4:30 Baghdad is 01:30 UTC
    t.now.t = new Date("2026-12-11T01:29:00Z"); await t.u.tick();
    assert.equal(t.fixes.asked, 0, "not before 4:30");
    t.now.t = new Date("2026-12-11T01:30:00Z"); await t.u.tick();
    assert.equal(t.fixes.asked, 1, "at 4:30");
    t.now.t = new Date("2026-12-11T01:31:00Z"); await t.u.tick();
    assert.equal(t.fixes.asked, 1, "once that night");
    t.now.t = new Date("2026-12-12T01:30:00Z"); await t.u.tick();
    assert.equal(t.fixes.asked, 2, "again the next night");
    assert.equal(t.u.status().problem, null);
    t.fixes.last = { at: t.now.t.getTime(), ok: false };
    assert.equal(t.u.status().problem, "UPDATE_POSTGRES_FAILED", "the owner sees it");
    t.now.t = new Date("2026-12-14T02:00:00Z");
    assert.equal(t.u.status().problem, null, "not forever");
  } finally { t.u.stop(); rmSync(t.dir, { recursive: true, force: true }); }
});
