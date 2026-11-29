// shared/ui/syriac-words.test.ts — one Syriac word for "bill" in every app: ܦܬܩܐ (owner, 2026-11-29). Before, it was
// spelled three ways (ܦܬܩܐ, ܦܛܩܐ, ܦܬܘܪܬܐ), and ܦܬܘܪܬܐ reads almost like ܦܬܘܪܐ, "table". Example: a gift on a bill
// with no table showed "ܦܬܘܪܬܐ #1161" on App orders, which a waiter can read as "table 1161". Checks every Syriac
// translation file and every cloud function's messages, so a new page cannot bring an old spelling back.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";

const files = [
  ...globSync("apps/*/app/**/i18n/syr.json"), ...globSync("apps/*/app/i18n/syr.json"), ...globSync("shared/**/syr.json"),
  ...globSync("cloud/functions/**/*.ts"),
].filter((f) => !f.includes("node_modules"));
// ܦܛܩ also covers the plural and suffixed forms (ܦܛܩ̈ܐ, ܦܛܩܗ)
const OLD = ["ܦܛܩ", "ܦܬܘܪܬܐ"];

test("the Syriac files are found", () => assert.ok(files.length > 20));
for (const f of files) test(`${f}: says "bill" as ܦܬܩܐ only`, () => {
  const s = readFileSync(f, "utf8");
  for (const w of OLD) assert.ok(!s.includes(w), `${f} spells "bill" as ${w}; use ܦܬܩܐ`);
});
