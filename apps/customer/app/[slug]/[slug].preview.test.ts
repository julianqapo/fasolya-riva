// apps/customer/app/[slug]/[slug].preview.test.ts — a shared link's preview names the place (go.fasolya.com/<slug> on
// WhatsApp), read for real from the development project as a visitor who is not signed in, the way the server reads it
// (NO DUMMY DATA RULE). Why: before, every link's card said only "Fasolya". Skipped when the repo's .env is
// missing (no development project to read).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { readPlace } from "@fasolya/services/supabase/customer";
import { previewOf } from "./[slug].preview.ts";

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
});

test("a link to no place gets Fasolya's plain card", { skip }, async () => {
  const p = await readPlace(URL!, KEY!, "no-such-place-zz9");
  assert.equal(p, null);
  assert.deepEqual(previewOf(p, ar), { title: "Fasolya" });
});

test("a closed place gets Fasolya's plain card, never its name", { skip }, async () => {
  const p = await readPlace(URL!, KEY!, SLUG);
  assert.ok(p);
  // the real row, closed: closing the only development restaurant to test this would stop everyone testing on it
  assert.deepEqual(previewOf({ ...p, isClosed: true }, ar), { title: "Fasolya" });
});

test("a read that takes too long gives up, so the page is never held up", { skip }, async () => {
  await assert.rejects(readPlace(URL!, KEY!, SLUG, 1), (e: { code?: string }) => e.code === "TIMEOUT");
});
