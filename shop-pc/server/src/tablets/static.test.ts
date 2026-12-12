// shop-pc/server/src/tablets/static.test.ts — the app's files (static.ts): pages by folder, the business type's manifest and icons,
// and never a file outside the app folder.
import { test } from "node:test";
import assert from "node:assert/strict";
import { chmodSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { reportTo } from "./guard.ts";
import { resolveAppFile, serveApp } from "./static.ts";

const root = mkdtempSync(join(tmpdir(), "fasolya-app-"));
const app = join(root, "out");
for (const f of ["index.html", "floor/index.html", "types/restaurant/manifest.webmanifest", "types/restaurant/icon.svg", "types/restaurant/favicon.ico", "brand/manifest.webmanifest", "brand/icon.svg",
  "brand/favicon.ico", "_next/static/a.js"]) {
  mkdirSync(join(app, f, ".."), { recursive: true });
  writeFileSync(join(app, f), "x");
}
writeFileSync(join(root, "secret.txt"), "key");

test("pages, the type's own files and build files", () => {
  assert.equal(resolveAppFile(app, "restaurant", "/"), join(app, "index.html"));
  assert.equal(resolveAppFile(app, "restaurant", "/floor/"), join(app, "floor/index.html"));
  assert.equal(resolveAppFile(app, "restaurant", "/floor"), join(app, "floor/index.html"));
  assert.equal(resolveAppFile(app, "restaurant", "/manifest.webmanifest"), join(app, "types/restaurant/manifest.webmanifest"));
  assert.equal(resolveAppFile(app, "restaurant", "/icon.svg"), join(app, "types/restaurant/icon.svg"));
  assert.equal(resolveAppFile(app, "restaurant", "/favicon.ico"), join(app, "types/restaurant/favicon.ico"), "the tab and icon services");
  assert.equal(resolveAppFile(app, "restaurant", "/_next/static/a.js"), join(app, "_next/static/a.js"));
});

test("a PC that does not know its business yet, or a type not built yet, gets the neutral Fasolya manifest and icons", () => {
  for (const type of [null, "hotel"]) {
    assert.equal(resolveAppFile(app, type, "/manifest.webmanifest"), join(app, "brand/manifest.webmanifest"), String(type));
    assert.equal(resolveAppFile(app, type, "/icon.svg"), join(app, "brand/icon.svg"), String(type));
    assert.equal(resolveAppFile(app, type, "/favicon.ico"), join(app, "brand/favicon.ico"), String(type));
  }
  assert.equal(resolveAppFile(app, null, "/floor/"), join(app, "floor/index.html"), "the pages are the same for every type");
});

test("never outside the app folder, and nothing for a missing file", () => {
  for (const p of ["/../secret.txt", "/%2e%2e/secret.txt", "/floor/../../secret.txt", "/%00", "/%E0%A4%A", "/missing.js"])
    assert.equal(resolveAppFile(app, "restaurant", p), null, p);
  assert.equal(resolveAppFile(app, "../..", "/manifest.webmanifest"), join(app, "brand/manifest.webmanifest"), "a type name that climbs out: the neutral one, never a file outside");
});

// before, the file's own error had no listener and ended the whole program
test("a file that cannot be read now cuts off that one answer; the next file still comes", async () => {
  writeFileSync(join(app, "locked.js"), "x");
  chmodSync(join(app, "locked.js"), 0o000);
  const told: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${(e as { code?: string }).code}`); return true; });
  const server = createServer((req, res) => serveApp(app, "restaurant", req, res, req.url!));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const at = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  // an administrator reads it anyway (some build machines): then there is nothing to check here
  if (process.getuid?.() !== 0 && process.platform !== "win32") await assert.rejects(fetch(`${at}/locked.js`).then((r) => r.text()), "cut off, never a half file");
  if (process.getuid?.() !== 0 && process.platform !== "win32") assert.deepEqual(told, ["reading a file of the app: EACCES"], "the developer hears it");
  told.length = 0;
  assert.equal(await (await fetch(`${at}/_next/static/a.js`)).text(), "x");
  // a tablet gone halfway through a file is not a failure
  writeFileSync(join(app, "big.js"), Buffer.alloc(20_000_000));
  const leave = new AbortController();
  const big = await fetch(`${at}/big.js`, { signal: leave.signal });
  await big.body!.getReader().read(); leave.abort();
  await new Promise((r) => setTimeout(r, 200));
  assert.deepEqual(told, []);
  reportTo(null);
  server.close(); server.closeAllConnections();
});
