// shared/ui/i18n.test.ts — the translate function, direction, and how numbers, money and dates are written
// (ui-instructions.txt section 4).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { dateLocale, formatPercent, formatUnitCost, createTranslator, applyLanguage, checkAmount, checkQuantity, parseAmount, parseQuantity, parseRate, amountText, groupAmount, ungroupAmount, formatMoney, roundMoney, formatNumber, formatQuantity, formatDateTime, isolate, LANGUAGES, DEFAULT_LANGUAGE } from "./i18n.ts";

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
test("on a shop PC's address a word's shop_pc form comes first; elsewhere it is never used", () => {
  const words = { "error.OFFLINE": "No internet", "error.OFFLINE.shop_pc": "The shop PC is not answering", close: "Close" };
  assert.equal(createTranslator(words, "restaurant", () => {}, true)("error.OFFLINE"), "The shop PC is not answering");
  assert.equal(createTranslator(words, "restaurant", () => {}, false)("error.OFFLINE"), "No internet");
  assert.equal(createTranslator(words, "restaurant", () => {}, true)("close"), "Close");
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

test("a quantity is read by the shape of what was typed, in any language's digits (owner, 2026-12-08)", () => {
  assert.equal(parseQuantity("1.005"), 1.005);                  // 1.005 × 1000 is 1004.999… in a computer: was refused
  assert.equal(parseQuantity("1.001"), 1.001);
  assert.equal(parseQuantity(" 12 "), 12);
  assert.equal(parseQuantity("۳"), 3);                          // Persian digits (Kurdish keyboards): were not read
  assert.equal(parseQuantity("٣"), 3);                          // Arabic digits
  assert.equal(parseQuantity("۱٫۵"), 1.5);                      // the Arabic decimal point
  assert.equal(parseQuantity("2."), 2);                         // still typing
  assert.equal(parseQuantity("99999999999.999"), 99999999999.999);   // the largest numeric(14,3)
  for (const bad of ["0x10", "1e3", "0b11", "0o7", "Infinity", "1,5", "1 000", "0", "0.000", "-2", "+2", "1.0005", ".5",
    "1.2.3", "abc", "", "100000000000"])
    assert.equal(parseQuantity(bad), null, `"${bad}" is not a quantity`);
});

test("no page reads typed numbers with its own copy of the digit reader", () => {
  // The quantity readers of Inventory and Suppliers were two copies of one mistake (owner, 2026-12-08). These three still
  // read a table number, an exchange rate and a bill number on their own, waiting for the owner's OK to use the shared
  // readers; the list only shrinks.
  const waiting = new Set(["apps/staff/app/(restaurant)/floor/floor.logic.ts", "apps/staff/app/(shared)/settings/settings.logic.ts",
    "apps/staff/app/(shared)/corrections/corrections.logic.ts"]);
  const root = join(import.meta.dirname, "..", "..");
  const found: string[] = [];
  const walk = (dir: string) => {
    for (const e of readdirSync(join(root, dir), { withFileTypes: true })) {
      const rel = `${dir}/${e.name}`;
      if (e.isDirectory()) { if (e.name !== "node_modules" && !e.name.startsWith(".")) walk(rel); }
      else if (/\.tsx?$/.test(e.name) && !e.name.endsWith(".test.ts") && readFileSync(join(root, rel), "utf8").includes("0x0660")) found.push(rel);
    }
  };
  walk("apps");
  assert.deepEqual(found.filter((f) => !waiting.has(f)), [], "use parseQuantity or parseAmount from shared/ui/i18n.ts");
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
  assert.deepEqual(checkAmount(""), { ok: false, code: "EMPTY" });
  assert.deepEqual(checkAmount("-50"), { ok: false, code: "NEGATIVE_VALUE" });
  assert.deepEqual(checkAmount("15000.1234"), { ok: false, code: "AMOUNT_DECIMALS" });
  assert.deepEqual(checkAmount("1000000000000001"), { ok: false, code: "NUMBER_TOO_BIG" });
  assert.deepEqual(checkAmount("abc"), { ok: false, code: "INVALID" });
  assert.deepEqual(checkAmount("15,000.5"), { ok: true, value: 15000.5 });
  assert.deepEqual(checkQuantity(""), { ok: false, code: "EMPTY" });
  assert.deepEqual(checkQuantity("-2"), { ok: false, code: "NEGATIVE_VALUE" });
  assert.deepEqual(checkQuantity("0"), { ok: false, code: "NEGATIVE_VALUE" });
  assert.deepEqual(checkQuantity("1.0005"), { ok: false, code: "QUANTITY_DECIMALS" });
  assert.deepEqual(checkQuantity("100000000000"), { ok: false, code: "NUMBER_TOO_BIG" });
  assert.deepEqual(checkQuantity("1,5"), { ok: false, code: "INVALID" });
  assert.deepEqual(checkQuantity("1.005"), { ok: true, value: 1.005 });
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

test("a quantity shows only the decimals it has, up to 3: 0.5 kg is never written \"1\"", () => {
  assert.equal(formatQuantity(2, "en"), "2");
  assert.equal(formatQuantity(0.5, "en"), "0.5");
  assert.equal(formatQuantity(1.25, "en"), "1.25");
  assert.equal(formatQuantity(0.125, "en"), "0.125");
  assert.equal(formatQuantity(1500.5, "en"), "1,500.5");
});

test("the cost of one unit shows what it is, never 0 for a gram that costs something (UNIT COST RULE)", () => {
  assert.match(formatUnitCost(0.00036, "USD", "en"), /0\.00036 USD/);
  assert.equal(formatUnitCost(750, "IQD", "en"), formatMoney(750, "IQD", "en"));
  assert.equal(formatUnitCost(0.4716, "IQD", "en"), formatMoney(0.4716, "IQD", "en"));
  assert.equal(formatUnitCost(0, "USD", "en"), formatMoney(0, "USD", "en"));
});

test("parseRate accepts Western, Arabic and Kurdish/Persian digits, separators and long decimal rates", () => {
  assert.equal(parseRate("1310"), 1310);
  assert.equal(parseRate("1,310.5"), 1310.5);
  assert.equal(parseRate("١٬٣١٠٫٥"), 1310.5, "Arabic digits and separators");
  assert.equal(parseRate("۱۳۱۰"), 1310, "Kurdish/Persian digits");
  assert.equal(parseRate("۱۳۱۰٫۲۵"), 1310.25, "Kurdish/Persian digits with decimal");
  assert.equal(parseRate("0.000763358778626"), 0.000763358778626, "15-decimal rate preserved");
  assert.equal(parseRate("0"), null);
  assert.equal(parseRate("-1310"), null);
  assert.equal(parseRate("1e3"), null);
  assert.equal(parseRate(""), null);
});

test("dateLocale never falls back to English for RTL languages and formatPercent uses Western digits", () => {
  for (const lang of ["ar", "ku", "syr"] as const) {
    assert.ok(!dateLocale(lang).startsWith("en"), `${lang}: dateLocale must stay RTL, got ${dateLocale(lang)}`);
    const out = formatDateTime(new Date("2026-12-13T20:16:00Z"), lang, "UTC", { weekday: "short", month: "short", day: "numeric" });
    assert.doesNotMatch(out, /\b(Sun|Mon|Tue|Wed|Thu|Fri|Sat|Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\b/, `${lang}: no English weekday/month fallback (${out})`);
  }
  assert.equal(formatPercent(0.25, "en"), "25%");
  for (const lang of ["ar", "ku", "syr"] as const) {
    assert.doesNotMatch(formatPercent(0.42, lang), /[٠-٩۰-۹]/, `${lang}: percent uses Western digits`);
  }
});
