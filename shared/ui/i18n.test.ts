// shared/ui/i18n.test.ts — the translate function, direction, and how numbers, money and dates are written
// (ui-instructions.txt section 4).
import { test } from "node:test";
import assert from "node:assert/strict";
import { createTranslator, applyLanguage, parseAmount, amountText, groupAmount, ungroupAmount, formatMoney, roundMoney, formatNumber, formatDateTime, isolate, LANGUAGES, DEFAULT_LANGUAGE } from "./i18n.ts";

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
test("money always shows its currency, as a plain number, in Western digits in every language", () => {
  assert.equal(formatMoney(1845000, "IQD", "en"), isolate("1,845,000 IQD"));
  assert.equal(formatMoney(1.5, "USD", "en"), isolate("1.50 USD"));
  assert.equal(formatMoney(10.25, "USD", "en"), isolate("10.25 USD"));
  assert.equal(formatMoney(6666.667, "IQD", "en"), isolate("6,666.667 IQD"));
  assert.equal(formatMoney(0.1 + 0.2, "KWD", "en"), isolate("0.30 KWD"));          // a float's tail never shows
  assert.equal(formatMoney(20, "USD", "en"), isolate("20 USD"));
  for (const lang of ["ar", "syr", "ku"] as const) {
    assert.match(formatMoney(1845000, "IQD", lang), /1.845.000 IQD/, lang);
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

test("an amount is read as people type it, in any language's digits, as a plain number", () => {
  assert.equal(parseAmount("15000"), 15000);
  assert.equal(parseAmount("15,000"), 15000);
  assert.equal(parseAmount("15 000"), 15000);
  assert.equal(parseAmount("١٥٬٠٠٠"), 15000);                   // Arabic digits and thousands mark
  assert.equal(parseAmount("۱۵۰۰۰"), 15000);                    // Persian digits (Kurdish keyboards)
  assert.equal(parseAmount("1.5"), 1.5);                        // 1.5 = 1.5, whatever the currency
  assert.equal(parseAmount("٢٫٥"), 2.5);
  assert.equal(parseAmount("1,250.75"), 1250.75);
  assert.equal(parseAmount("0.125"), 0.125);                    // 3 decimals: what the database keeps
  assert.equal(parseAmount("2."), 2);                           // still typing
  assert.equal(parseAmount("0"), 0);                            // free
  assert.equal(parseAmount("2.5555"), null);                    // more than 3 decimals (AMOUNT_DECIMALS)
  assert.equal(parseAmount("1000000000000001"), null);          // NUMBER LIMIT RULE
  assert.equal(parseAmount("-5"), null);
  assert.equal(parseAmount("abc"), null);
  assert.equal(parseAmount(""), null);
  assert.equal(parseAmount("1.2.3"), null);
  assert.equal(amountText(2.5), "2.5");
  assert.equal(amountText(15000), "15000");
  assert.equal(amountText(0.1 + 0.2), "0.3");
  assert.equal(roundMoney(6666.6666), 6666.667);
});

test("a typed amount shows its thousands marks, so 15000 and 15.000 never look alike", () => {
  assert.equal(groupAmount("15000"), "15,000");
  assert.equal(groupAmount("15.000"), "15.000");                 // fifteen, as typed
  assert.equal(groupAmount("1234567.5"), "1,234,567.5");
  assert.equal(groupAmount("1000."), "1,000.");                  // the point just typed stays
  assert.equal(groupAmount("15,0000"), "150,000");               // a mark typed in the wrong place is moved
  assert.equal(groupAmount(""), "");
  assert.equal(groupAmount("١٥٠٠٠"), "١٥٠٠٠");                   // other digits are left as typed; parseAmount reads them
  assert.equal(ungroupAmount("1,234,567.5"), "1234567.5");
  for (const typed of ["15000", "15.000", "1234567.5", "0.5"]) assert.equal(parseAmount(groupAmount(typed)), parseAmount(typed));
});
