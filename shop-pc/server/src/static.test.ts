// shop-pc/server/src/static.test.ts — the app's files (static.ts): pages by folder, the business type's manifest and icons,
// and never a file outside the app folder.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { resolveAppFile } from "./static.ts";

const root = mkdtempSync(join(tmpdir(), "fasolya-app-"));
const app = join(root, "out");
for (const f of ["index.html", "floor/index.html", "types/restaurant/manifest.webmanifest", "types/restaurant/icon.svg", "_next/static/a.js"]) {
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
  assert.equal(resolveAppFile(app, "restaurant", "/_next/static/a.js"), join(app, "_next/static/a.js"));
});

test("never outside the app folder, and nothing for a missing file", () => {
  for (const p of ["/../secret.txt", "/%2e%2e/secret.txt", "/floor/../../secret.txt", "/%00", "/%E0%A4%A", "/missing.js"])
    assert.equal(resolveAppFile(app, "restaurant", p), null, p);
  assert.equal(resolveAppFile(app, "../..", "/manifest.webmanifest"), null, "a type name that climbs out");
});
