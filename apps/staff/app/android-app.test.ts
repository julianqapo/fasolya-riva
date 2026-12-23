// apps/staff/app/android-app.test.ts — the staff app shown inside Fasolya's Android app (apps/staff-android), and what the shop PC's setup
// page says of it. Which device is offered it: shared/ui/android-app.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("inside the Android app: no unprotected emergency page, and a way to another shop", () => {
  const src = readFileSync(new URL("./shop-pc-emergency.tsx", import.meta.url), "utf8");
  assert.match(src, /const link = show && !here && !app \? saved\(\) : null;/);
  assert.match(src, /\{app && [^\n]*fasolya-app:\/\/shop/);
});

test("the setup page names the login page's own button, in every language", () => {
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const words = (page: string) => JSON.parse(readFileSync(new URL(`./${page}/i18n/${lang}.json`, import.meta.url), "utf8")) as Record<string, string>;
    assert.ok(words("setup")["app_address.android"].includes(words("login").android_app), lang);
  }
});
