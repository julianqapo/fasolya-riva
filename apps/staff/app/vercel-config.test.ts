// apps/staff/app/vercel-config.test.ts — apps/staff/vercel.json holds only keys Vercel accepts (CLAUDE.md section 2,
// Deploying on Vercel). Why: JSON has no comments, and the file's header note was once written as a "$comment" key;
// Vercel refused every build of the staff app with "should NOT have additional property `$comment`". The file's
// explanation lives in docs/staff/business-types/restaurant.md instead.
// Also: every address the staff app is served on finds its type's manifest and icons. Why: the service worker saves
// /manifest.webmanifest when it installs; one missing file fails the install, and the notifications switch then waits
// for a service worker that never comes. Example: on an address the rule did not match, the switch only ever timed out.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Vercel's top-level settings (https://openapi.vercel.sh/vercel.json); a new one is added here when the file needs it
const ALLOWED = ["$schema", "buildCommand", "cleanUrls", "crons", "devCommand", "framework", "functions", "headers",
  "ignoreCommand", "images", "installCommand", "outputDirectory", "public", "redirects", "regions", "rewrites", "trailingSlash"];

test("apps/staff/vercel.json has only keys Vercel accepts", () => {
  const config = JSON.parse(readFileSync(new URL("../vercel.json", import.meta.url), "utf8"));
  for (const key of Object.keys(config)) assert.ok(ALLOWED.includes(key), `vercel.json: Vercel refuses the key "${key}"`);
});

// the rule's host pattern, matched the way Vercel matches it (the whole address); its "type" group picks public/types/<type>/
const rule = JSON.parse(readFileSync(new URL("../vercel.json", import.meta.url), "utf8")).rewrites
  .find((r: { destination: string }) => r.destination === "/types/:type/:file");
const typeFor = (host: string) => new RegExp(`^${rule.has[0].value}$`).exec(host)?.groups?.type ?? null;

test("the type's manifest and icons are found on its address", () => {
  assert.equal(typeFor("restaurant.fasolya.com"), "restaurant");
  assert.equal(typeFor("hotel.fasolya.com"), "hotel");
  // the development copy (branch dev, development database, owner 2026-12-21) opens as its type's app too
  assert.equal(typeFor("restaurant.dev.fasolya.com"), "restaurant");
});
test("no other address is taken for a type", () => {
  for (const host of ["fasolya-staff-abc.vercel.app", "fasolya.com", "riva.local.fasolya.com", "restaurant.test.fasolya.com", "restaurant.fasolya.com.evil.com"])
    assert.equal(typeFor(host), null, host);
});
test("the rule serves exactly the files the page and the service worker ask for", () => {
  for (const f of ["manifest.webmanifest", "icon.svg", "apple-touch-icon.png", "badge.png", "favicon.ico"]) assert.ok(rule.source.includes(f), f);
  const rewrites = JSON.parse(readFileSync(new URL("../vercel.json", import.meta.url), "utf8")).rewrites as { source: string; destination: string }[];
  const fallback = rewrites.find((r) => r.destination === "/brand/:file");
  assert.ok(fallback, "non-type hosts (e.g. Vercel previews) fall back to public/brand/");
  assert.equal(fallback.source, rule.source);
});
