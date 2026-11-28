// apps/customer/app/manifest.test.ts — guard: the customer app installs as one general app, "Fasolya", with the brand
// logo, and every icon it names exists (CLAUDE.md section 6; ui-instructions.txt section 1). Why: an installed app whose
// icon file is missing shows the browser's grey default on the customer's home screen.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

const pub = join(import.meta.dirname, "..", "public");

test("the customer app's manifest is Fasolya, starts at go.fasolya.com/, and all its icons exist", () => {
  const m = JSON.parse(readFileSync(join(pub, "manifest.webmanifest"), "utf8")) as { name: string; start_url: string; icons: { src: string; purpose: string }[] };
  assert.equal(m.name, "Fasolya");
  assert.equal(m.start_url, "/");
  for (const i of m.icons) assert.ok(existsSync(join(pub, i.src)), `${i.src} exists`);
  assert.ok(m.icons.some(i => i.purpose === "maskable"), "a maskable icon for Android");
  for (const f of ["icon.svg", "apple-touch-icon.png"]) assert.ok(existsSync(join(pub, f)), `${f} exists (browser tab, iPhone)`);
});
