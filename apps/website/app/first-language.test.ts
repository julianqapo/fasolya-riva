// apps/website/app/first-language.test.ts — fasolya.com/ sends a visitor to their own language's address: a choice made on
// this browser first, else the device's language on a first visit; never a search engine or a link preview.
import { test } from "node:test";
import assert from "node:assert/strict";
import { runInNewContext } from "node:vm";
import { STORAGE } from "@fasolya/ui/boot";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { firstLanguageScript } from "./first-language.ts";

function visit(stored: string | null, languages: string[], userAgent = "Mozilla/5.0 (iPhone) Safari", hash = "") {
  let to: string | null = null;
  runInNewContext(firstLanguageScript(Object.keys(LANGUAGES)), {   // the site has an address for every app language
    localStorage: { getItem: (k: string) => (k === STORAGE.language ? stored : null) },
    navigator: { languages, userAgent },
    location: { hash, replace: (u: string) => { to = u; } },
    RegExp, String,
  });
  return to;
}

test("first visit: the device's language when the site has it; Arabic stays on fasolya.com/", () => {
  assert.equal(visit(null, ["en-CA", "fr"]), "/en/");
  assert.equal(visit(null, ["ckb-IQ"]), "/ku/");
  assert.equal(visit(null, ["fr", "syr"]), "/syr/");
  assert.equal(visit(null, ["ar-IQ", "en"]), null, "Arabic is this page");
  assert.equal(visit(null, ["fr", "de"]), null, "none of ours: Arabic, this page");
});
test("a choice made on this browser wins over the device", () => {
  assert.equal(visit("ar", ["en-US"]), null);
  assert.equal(visit("ku", ["en-US"]), "/ku/");
});
test("a link to a window keeps its window: fasolya.com/#download opens it in the visitor's language", () => {
  assert.equal(visit(null, ["en-US"], undefined, "#download"), "/en/#download");
});
test("search engines and link previews are never sent anywhere", () => {
  for (const ua of ["Mozilla/5.0 (compatible; Googlebot/2.1)", "Mozilla/5.0 (compatible; bingbot/2.0)", "WhatsApp/2.23", "facebookexternalhit/1.1"])
    assert.equal(visit(null, ["en-US"], ua), null, ua);
});
