// apps/staff/app/manifest.test.ts — the installed app's bars are the app's own grey, never the orange accent. Why: Android
// paints the bars around an installed app with the manifest's theme_color; orange there showed as a thick orange line
// under a grey app (owner, 2026-11-29). It must match the page's own colour (layout.tsx themeColor, light: #F2F2F7).
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";

const manifests = globSync("apps/staff/public/types/*/manifest.webmanifest");

test("every type's manifest is found", () => assert.ok(manifests.length >= 1));
for (const f of manifests) test(`${f}: its bars are the page's grey`, () => {
  const m = JSON.parse(readFileSync(f, "utf8"));
  assert.equal(m.theme_color, "#F2F2F7");
  assert.equal(m.background_color, "#F2F2F7");
});
