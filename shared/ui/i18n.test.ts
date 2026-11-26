// shared/ui/i18n.test.ts — the translate function, direction, and how numbers, money and dates are written
// (ui-instructions.txt section 4).
import { test } from "node:test";
import assert from "node:assert/strict";
import { createTranslator, applyLanguage, formatMoney, formatNumber, formatDateTime, isolate, LANGUAGES, DEFAULT_LANGUAGE } from "./i18n.ts";

test("Arabic is the default; ar, syr and ku are right to left, en left to right", () => {
  assert.equal(DEFAULT_LANGUAGE, "ar");
  assert.deepEqual(Object.entries(LANGUAGES).map(([k, v]) => `${k}:${v.dir}`).sort(), ["ar:rtl", "en:ltr", "ku:rtl", "syr:rtl"]);
});
test("a word that differs by business type uses its type's key, else the plain key", () => {
  const t = createTranslator({ "place.restaurant": "Table", "place.hotel": "Room", close: "Close" }, "restaurant");
  assert.equal(t("place"), "Table");
  assert.equal(createTranslator({ "place.restaurant": "Table", "place.hotel": "Room" }, "hotel")("place"), "Room");
  assert.equal(t("close"), "Close");
});
test("a missing key shows the key (never an empty space) and is reported", () => {
  const missing: string[] = [];
  assert.equal(createTranslator({}, "restaurant", (k) => missing.push(k))("pay"), "pay");
  assert.deepEqual(missing, ["pay"]);
});
test("placeholders are filled; an unknown one is left as it is", () => {
  const t = createTranslator({ hello: "Table {n} of {total}" });
  assert.equal(t("hello", { n: 5, total: 30 }), "Table 5 of 30");
  assert.equal(t("hello", { n: 5 }), "Table 5 of {total}");
});
test("switching language sets lang and dir on the page, with no reload", () => {
  const root = { lang: "", dir: "" };
  applyLanguage(root, "ku"); assert.deepEqual(root, { lang: "ku", dir: "rtl" });
  applyLanguage(root, "en"); assert.deepEqual(root, { lang: "en", dir: "ltr" });
});
test("money always shows its currency, from the smallest unit, in Western digits in every language", () => {
  assert.equal(formatMoney(1845000, "IQD", 0, "en"), isolate("1,845,000 IQD"));
  assert.equal(formatMoney(150, "USD", 2, "en"), isolate("1.50 USD"));
  for (const lang of ["ar", "syr", "ku"] as const) {
    assert.match(formatMoney(1845000, "IQD", 0, lang), /1.845.000 IQD/, lang);
    assert.doesNotMatch(formatNumber(1234567, lang), /[٠-٩۰-۹]/, `${lang}: no Arabic-Indic digits`);
  }
});
test("text of the other direction is isolated so it cannot jumble the sentence", () => {
  assert.equal(isolate("Burger"), "⁨Burger⁩");
});
test("dates are written in the business's time zone", () => {
  const d = new Date("2026-11-26T19:30:00Z");
  assert.match(formatDateTime(d, "en", "Asia/Baghdad", { hour: "2-digit", minute: "2-digit", hour12: false }), /22:30/);
  assert.match(formatDateTime(d, "en", "America/Toronto", { hour: "2-digit", minute: "2-digit", hour12: false }), /14:30/);
});
