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
// full screen: Android hides its own bars, so the app is one piece from top to bottom in light and dark (owner,
// 2026-11-29). With bars, the bottom strip took one fixed colour from theme_color and showed as a band under a dark app.
// iPhone ignores it and opens as before. install.ts and push.ts count "fullscreen" as installed too.
for (const f of manifests) test(`${f}: opens full screen`, () => {
  assert.equal(JSON.parse(readFileSync(f, "utf8")).display, "fullscreen");
});

// the notification's status-bar icon (sw.js badge): Android keeps only its shape and paints it white, so it must be the
// logo in white on see-through. The full-colour square it used before showed as a plain white square (owner, 2026-11-29).
import sharp from "sharp";
for (const f of globSync("apps/staff/public/types/*/badge.png")) test(`${f}: a white shape on see-through`, async () => {
  const { data } = await sharp(f).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
  let clear = 0, shape = 0;
  for (let i = 0; i < data.length; i += 4) {
    if (data[i + 3] === 0) { clear++; continue; }
    shape++;
    assert.ok(data[i] > 240 && data[i + 1] > 240 && data[i + 2] > 240, "every visible pixel is white");
  }
  assert.ok(clear > data.length / 4 / 5 && shape > data.length / 4 / 5, "both see-through and shape");
});
test("every type has its badge", () => assert.equal(globSync("apps/staff/public/types/*/badge.png").length, manifests.length));
