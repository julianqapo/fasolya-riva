// apps/customer/app/[slug]/[slug].preview.test.ts — a shared link's preview names the place (go.fasolya.com/<slug> on
// WhatsApp), read for real from the development project as a visitor who is not signed in, the way the server reads it
// (NO DUMMY DATA RULE), and what search engines are told about it. Why: before, every link's card said only "Fasolya".
// Skipped when the repo's .env is missing (no development project to read).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { readPlace } from "@fasolya/services/supabase/customer";
import { placeData, previewOf } from "./[slug].preview.ts";

const ENV = ".env";
if (existsSync(ENV)) process.loadEnvFile(ENV);
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL, KEY = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
const skip = !URL || !KEY ? `no development project in ${ENV}` : false;
const ar = JSON.parse(readFileSync("apps/customer/app/i18n/ar.json", "utf8")) as Record<string, string>;
const SLUG = "riva-test";   // Riva Test Restaurant, the development project's restaurant, made by scripts/dev-seed.sql through the real functions

test("a place's link shows its name, what it is in Arabic, and Fasolya's logo", { skip }, async () => {
  const p = await readPlace(URL!, KEY!, SLUG);
  assert.ok(p, `the development project has the place ${SLUG}`);
  const m = previewOf(p, ar);
  assert.equal(m.title, p.name);
  assert.ok(String(m.description).startsWith(ar[`kind_of.${p.type}`]), `the line starts with what it is: ${m.description}`);
  assert.equal(m.openGraph?.title, p.name);
  assert.deepEqual((m.openGraph?.images as { url: string }[])[0].url, "/icon-512.png");
  assert.deepEqual(m.alternates, { canonical: `/${SLUG}` }, "one address for Google, lower case");
  assert.deepEqual(m.robots, p.inSearch ? undefined : { index: false }, "search engines follow the owner's choice");
});

test("search engines show a place only when its owner listed it (SEARCH LISTING RULE)", { skip }, async () => {
  const p = (await readPlace(URL!, KEY!, SLUG))!;
  assert.equal(typeof p.inSearch, "boolean", "get_business says in_search");
  assert.equal(previewOf({ ...p, inSearch: true }, ar).robots, undefined, "listed: may be shown");
  assert.deepEqual(previewOf({ ...p, inSearch: false }, ar).robots, { index: false }, "not listed: left out");
  assert.equal(previewOf({ ...p, inSearch: false }, ar).title, p.name, "the shared link's card still names it");
});

test("search engines are told what the place is: a restaurant, its address and its menu", { skip }, async () => {
  const p = await readPlace(URL!, KEY!, SLUG);
  assert.ok(p);
  const d = JSON.parse(placeData(p)!);
  assert.equal(d["@type"], "Restaurant");
  assert.equal(d.name, p.name);
  assert.equal(d.url, `https://go.fasolya.com/${SLUG}`);
  assert.equal(d.hasMenu, d.url);
  if (p.city) assert.equal(d.address.addressLocality, p.city.en || p.city.ar);
  // a name holding "</script>" never closes the script it sits in
  assert.ok(!placeData({ ...p, name: "</script><b>x" })!.includes("<"));
});

test("a place that could not be read gets the plain card, still allowed in search", () => {
  // a slow database while Google reads the page must never take a real place out of its results
  assert.deepEqual(previewOf(undefined, ar), { title: "Fasolya" });
  assert.equal(placeData(undefined), null);
});

test("a link to no place gets Fasolya's plain card, left out of search", { skip }, async () => {
  const p = await readPlace(URL!, KEY!, "no-such-place-zz9");
  assert.equal(p, null);
  assert.deepEqual(previewOf(p, ar), { title: "Fasolya", robots: { index: false } });
  assert.equal(placeData(p), null);
});

test("a closed place gets Fasolya's plain card, never its name, and is left out of search", { skip }, async () => {
  const p = await readPlace(URL!, KEY!, SLUG);
  assert.ok(p);
  // the real row, closed: closing the only development restaurant to test this would stop everyone testing on it
  assert.deepEqual(previewOf({ ...p, isClosed: true }, ar), { title: "Fasolya", robots: { index: false } });
  assert.equal(placeData({ ...p, isClosed: true }), null);
});

test("a read that takes too long gives up, so the page is never held up", { skip }, async () => {
  await assert.rejects(readPlace(URL!, KEY!, SLUG, 1), (e: { code?: string }) => e.code === "TIMEOUT");
});
