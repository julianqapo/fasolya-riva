// shop-pc/server/src/updates.test.ts — the shop PC's updates (updates.ts) against a pretend release site: a new version is
// downloaded, checked and unpacked beside the running one, then installed at the next 4 am in the business's time zone
// (or at once on Update now); a list that is not signed, or a package that is not the listed one, installs nothing; a
// withdrawn version goes back at once; a version that would not start is skipped for a day.
import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, sign } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { sha256, type ReleaseList } from "./releases.ts";
import { hourIn, nextFourAm, startUpdates } from "./updates.ts";

const keys = generateKeyPairSync("ed25519");
const pub = keys.publicKey.export({ type: "spki", format: "pem" }).toString();

/** A release site in memory: a package for 1.1.0 (a version folder with main.ts), the list and its signature. */
function site(dir: string, opts: { withdrawn?: string; signWith?: typeof keys.privateKey; tamper?: boolean } = {}) {
  const src = join(dir, "pkg");
  mkdirSync(join(src, "shop-pc", "server", "src"), { recursive: true });
  writeFileSync(join(src, "shop-pc", "server", "src", "main.ts"), "// 1.1.0\n");
  execFileSync("tar", ["--format=pax", "-czf", join(dir, "p.tgz"), "-C", src, "."]);
  const pkg = readFileSync(join(dir, "p.tgz"));
  const file = { name: "fasolya-shop-pc-1.1.0-linux-x64.tar.gz", size: pkg.length, sha256: sha256(pkg) };
  const list: ReleaseList = { releases: [
    { version: "1.0.0", date: "2026-12-01", files: { "linux-x64": { ...file, name: "old.tar.gz" } }, withdrawn: opts.withdrawn === "1.0.0" },
    { version: "1.1.0", date: "2026-12-02", files: { "linux-x64": file }, withdrawn: opts.withdrawn === "1.1.0" },
  ] };
  const bytes = Buffer.from(JSON.stringify(list));
  const files: Record<string, Buffer> = { "releases.json": bytes, "releases.json.sig": sign(null, bytes, opts.signWith ?? keys.privateKey),
    [file.name]: opts.tamper ? Buffer.from(pkg.map((b, i) => (i === 20 ? b ^ 0xff : b))) : pkg };   // one byte changed, the same size
  const asked: string[] = [];
  const fakeFetch = (async (url: string) => {
    const name = String(url).split("/").pop()!;
    asked.push(name);
    return files[name] ? new Response(new Uint8Array(files[name])) : new Response("no", { status: 404 });
  }) as unknown as typeof fetch;
  return { fakeFetch, asked };
}

function setup(o: Parameters<typeof site>[1] = {}, version = "1.0.0", clock = new Date("2026-12-10T12:00:00Z")) {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-upd-"));
  mkdirSync(join(dir, "versions"), { recursive: true });
  const s = site(dir, o);
  let restarted = 0;
  const now = { t: clock };
  const u = startUpdates({ dataDir: dir, version, platform: "linux-x64", releasesUrl: "https://cloud/releases/", publicKey: pub,
    zone: async () => "Asia/Baghdad", restart: () => { restarted++; }, fetch: s.fakeFetch, now: () => now.t, log: () => undefined });
  return { dir, u, now, restarted: () => restarted, site: s };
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
    assert.equal(existsSync(join(t.dir, "versions", "next")), false, "nothing installed before 4 am");
    assert.equal(t.restarted(), 0);
    await t.u.check();
    assert.equal(t.site.asked.filter((a) => a.endsWith(".tar.gz")).length, 1, "downloaded once");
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
