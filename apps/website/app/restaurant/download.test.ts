// apps/website/app/restaurant/download.test.ts — the Download window links only to the newest version not withdrawn that has
// installers, and a list that is not what the release workflow writes gives no link at all (download.ts). The lists are
// written here as the workflow writes releases.json (scripts/release/publish.ts); no database is involved.
import { test } from "node:test";
import assert from "node:assert/strict";
import { bucketFile, newestInstallers, readReleasesResponse } from "./download.ts";

const CLOUD = "https://p.supabase.co";
const file = (name: string) => ({ name, size: 95_000_000, sha256: "a".repeat(64) });

test("the newest version with installers, not the one with the biggest text", () => {
  const got = newestInstallers({ releases: [
    { version: "1.9.0", installers: { "win32-x64": file("Fasolya-Setup-1.9.0.exe") } },
    { version: "1.10.0", installers: { "win32-x64": file("Fasolya-Setup-1.10.0.exe"), "linux-arm64": file("fasolya-shop-pc_1.10.0_arm64.deb") } },
  ] }, CLOUD);
  assert.equal(got?.version, "1.10.0");
  assert.equal(got?.files[0].href, "https://p.supabase.co/storage/v1/object/public/releases/Fasolya-Setup-1.10.0.exe");
  assert.deepEqual(got?.files.map((f) => f.platform), ["win32-x64", "linux-arm64"]);   // in the order shown, only those there
});

test("a withdrawn version and one without installers are skipped", () => {
  const got = newestInstallers({ releases: [
    { version: "1.1.0", installers: { "linux-x64": file("fasolya-shop-pc_1.1.0_amd64.deb") } },
    { version: "1.2.0", withdrawn: true, installers: { "linux-x64": file("fasolya-shop-pc_1.2.0_amd64.deb") } },
    { version: "1.3.0", files: {} },
  ] }, CLOUD);
  assert.equal(got?.version, "1.1.0");
});

test("nothing released, or a list that is not one: no link", () => {
  for (const list of [null, "x", {}, { releases: "x" }, { releases: [] }, { releases: [{ version: "1.0", installers: { "win32-x64": file("a.exe") } }] },
    { releases: [{ version: "1.0.0", installers: { "win32-x64": file("../../x.exe") } }] },
    { releases: [{ version: "1.0.0", installers: { "win32-x64": { name: "a.exe", size: -1 } } }] }]) {
    assert.equal(newestInstallers(list, CLOUD), null, JSON.stringify(list));
  }
});

test("the file's address in the public releases bucket", () => {
  assert.equal(bucketFile("https://p.supabase.co/", "Fasolya-Setup-1.0.0.exe"), "https://p.supabase.co/storage/v1/object/public/releases/Fasolya-Setup-1.0.0.exe");
});

test("readReleasesResponse treats 400/404 as none, and rejects 5xx/429 or corrupt 200 as offline", async () => {
  const ok = await readReleasesResponse({
    ok: true, status: 200,
    json: async () => ({ releases: [{ version: "1.0.0", installers: { "win32-x64": file("Fasolya-Setup-1.0.0.exe") } }] }),
  }, CLOUD);
  assert.equal(ok?.version, "1.0.0");
  assert.equal(await readReleasesResponse({ ok: true, status: 200, json: async () => ({ releases: [] }) }, CLOUD), null);
  assert.equal(await readReleasesResponse({ ok: false, status: 404, json: async () => null }, CLOUD), null);
  assert.equal(await readReleasesResponse({ ok: false, status: 400, json: async () => null }, CLOUD), null);
  await assert.rejects(() => readReleasesResponse({ ok: true, status: 200, json: async () => { throw new SyntaxError("bad json"); } }, CLOUD));
  await assert.rejects(() => readReleasesResponse({ ok: true, status: 200, json: async () => ({}) }, CLOUD), /INVALID_RELEASES/);
  for (const status of [429, 500, 502, 503]) {
    await assert.rejects(() => readReleasesResponse({ ok: false, status, json: async () => null }, CLOUD), /HTTP/);
  }
});
