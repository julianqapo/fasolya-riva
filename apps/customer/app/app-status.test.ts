// apps/customer/app/app-status.test.ts — guards for two rules the customer app once missed (2026-12-02), so they cannot
// be dropped again:
//   1. every page has an error boundary (CLAUDE.md section 9): error.tsx draws "Something went wrong" with Try again in
//      the customer frame, and global-error.tsx catches a crash of what every page sits in; both in the four languages;
//   2. the installed app learns of a new version (CLAUDE.md section 2, Releases and updates): the build writes
//      /version.json with the version it puts into the app, the frame shows "New version ready", and the service worker
//      never answers /version.json from its copy (else the app would compare its version with its own old file).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { PHASE_DEVELOPMENT_SERVER, PHASE_PRODUCTION_BUILD } from "next/constants.js";

const read = (f: string) => readFileSync(`apps/customer/app/${f}`, "utf8");
const LANGS = ["en", "ar", "syr", "ku"];

test("a crashed page shows Something went wrong with Try again, inside the frame", () => {
  const src = read("error.tsx");
  assert.match(src, /^"use client";/, "error.tsx must be a client component (Next.js)");
  assert.match(src, /<CustomerShell\b/, "the tabs stay, so the customer can move on");
  assert.match(src, /onClick=\{reset\}/, "Try again draws the page again");
  assert.match(src, /console\.error/, "an unforeseen crash is logged for the developer");
});

test("a crash of the whole app has its own page, with its own <html>", () => {
  const src = read("global-error.tsx");
  assert.match(src, /^"use client";/);
  assert.match(src, /<html\b[\s\S]*<body\b/, "global-error replaces the root layout, so it brings <html> and <body>");
  assert.match(src, /location\.reload\(\)/, "Try again reloads the app");
});

test("the error pages' words and help exist in every language", () => {
  for (const lang of LANGS) {
    // the error pages' own words are shared with the staff app (shared/ui/i18n/); "This page did not load" is the customer's
    const words = { ...JSON.parse(readFileSync(`shared/ui/i18n/${lang}.json`, "utf8")), ...JSON.parse(read(`i18n/${lang}.json`)) } as Record<string, string>;
    for (const key of ["crashed.title", "crashed.sub", "crashed.line", "load_failed", "try_again", "help.crashed.title", "help.crashed.purpose",
      "help.crashed.step.1", "help.crashed.step.2", "help.crashed_retry.summary", "help.crashed_retry.step.1"])
      assert.ok(words[key], `no ${lang} text for "${key}"`);
  }
});

test("the build writes /version.json with the version it puts into the app; development compares nothing", async () => {
  const out = "apps/customer/public/version.json";
  const before = existsSync(out) ? readFileSync(out, "utf8") : null;
  try {
    process.env.APP_VERSION = "9.9.9-test";
    const { default: config } = await import("../next.config.ts");
    const built = config(PHASE_PRODUCTION_BUILD);
    assert.equal(built.env?.NEXT_PUBLIC_APP_VERSION, "9.9.9-test");
    assert.deepEqual(JSON.parse(readFileSync(out, "utf8")), { version: "9.9.9-test" });
    assert.equal(config(PHASE_DEVELOPMENT_SERVER).env?.NEXT_PUBLIC_APP_VERSION, "");
  } finally {
    delete process.env.APP_VERSION;
    if (before === null) rmSync(out, { force: true }); else writeFileSync(out, before);   // leave the file as the last build wrote it
  }
});

test("every page's frame shows New version ready", () => {
  const src = read("customer-shell.tsx");
  assert.match(src, /<NewVersionNotice \/>/);
  assert.equal((src.match(/<Notices banner={!p.noInstallBanner} \/>/g) ?? []).length, 4, "phone, tablet, large screen and a visitor's frame each show the notices");
});

test("the service worker always asks the network for /version.json", () => {
  const sw = readFileSync("apps/customer/public/sw.js", "utf8");
  assert.match(sw, /url\.pathname === "\/version\.json"\) return;/);
});
