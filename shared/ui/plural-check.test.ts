// shared/ui/plural-check.test.ts — counted texts take the form their number needs (PLURAL RULE, ui-instructions.txt
// section 4): the translator's choice, and a guard that every counted text has its forms in every language that needs them.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { dirname } from "node:path";
import { createTranslator, pluralForm, PLURAL_FORMS, LANGUAGES, type Language } from "./i18n.ts";

const words = (folder: string, lang: Language): Record<string, string> =>
  JSON.parse(readFileSync(`${folder}/i18n/${lang}.json`, "utf8"));
const bookings = "apps/staff/app/(restaurant)/bookings";

test("Arabic picks zero, one, two, few, many and other; English one and other", () => {
  assert.deepEqual([0, 1, 2, 3, 10, 11, 99, 100, 102].map((n) => pluralForm(n, "ar")),
    ["zero", "one", "two", "few", "few", "many", "many", "other", "other"]);
  assert.deepEqual([1, 2, 0].map((n) => pluralForm(n, "en")), ["one", "other", "other"]);
});

test("the bookings count reads right in Arabic for 1, 2, 3, 11 and 100, and in English for 1 and 2", () => {
  const ar = createTranslator(words(bookings, "ar"), "restaurant", () => {}, false, "ar");
  assert.deepEqual([1, 2, 3, 11, 100].map((n) => ar("people_n", { n })),
    ["شخص واحد سيأتي", "شخصان سيأتيان", "3 أشخاص سيأتون", "11 شخصًا سيأتون", "100 شخص سيأتون"]);
  const en = createTranslator(words(bookings, "en"), "restaurant", () => {}, false, "en");
  assert.deepEqual([1, 2].map((n) => en("people_n", { n })), ["1 person still to come", "2 people still to come"]);
});

test("the count is the last number of {n}, else {total}; formatted numbers and a text with no form still work", () => {
  const t = createTranslator({ c: "{n} حجز", "c.few": "{n} حجوزات", "c.many": "{n} حجزًا", p: "{done} من {total} صورة", "p.few": "{done} من {total} صور" },
    undefined, () => {}, false, "ar");
  assert.equal(t("c", { n: "1 من 12" }), "1 من 12 حجزًا");      // a table's "loaded of total" agrees with the total
  assert.equal(t("c", { n: "5 من 5" }), "5 من 5 حجوزات");
  assert.equal(t("c", { n: "1,845" }), "1,845 حجزًا");          // 1845 ends in 45: "many"
  assert.equal(t("c", { n: "1,800" }), "1,800 حجز");            // 1800: "other"
  assert.equal(t("p", { done: 1, total: 4 }), "1 من 4 صور");
  assert.equal(t("c", { n: "#" }), "# حجز");                     // no number: the plain key
  assert.equal(createTranslator({ c: "{n} x" })("c", { n: 3 }), "3 x");   // no language given: the plain key
});

// Guard: a text that puts a counted English noun after {n} or {total} ("{n} suppliers", "{done} of {total} photos"), and
// the few counted texts whose English word is an abbreviation, must have the forms each language needs. The plain key is
// the "other" form. Arabic needs zero, one, two, few and many; English one. Kurdish Sorani keeps the noun singular after
// every number, so its plain key is right; Syriac adds "one" where it has the singular word (pending-issues.md).
// Why: a new counted text written with one noun read "1 حجوزات" on every list until someone noticed.
const COUNTED_EN = /\{(?:n|total)\} (?:\w+ )?(?!is\b|was\b|goes\b)(?:[a-z]+s|people)\b/;
const ALSO_COUNTED = new Set(["legend.late", "progress.minutes"]);   // English "min" is not plural, Arabic "دقيقة" is
const NEEDS: Record<Language, readonly string[]> = { ar: PLURAL_FORMS, en: ["one"], ku: [], syr: [] };

const folders = globSync("{apps,shared}/**/i18n/en.json").map((f) => dirname(dirname(f))).filter((f) => !f.includes("/out/"));

for (const folder of folders) {
  test(`${folder}: every counted text has its plural forms`, () => {
    const en = words(folder, "en");
    for (const [key, text] of Object.entries(en)) {
      if (/\.(zero|one|two|few|many)$/.test(key) || !(COUNTED_EN.test(text) || ALSO_COUNTED.has(key))) continue;
      for (const lang of Object.keys(LANGUAGES) as Language[]) {
        const w = words(folder, lang);
        for (const form of NEEDS[lang]) assert.ok(w[`${key}.${form}`], `${folder}/i18n/${lang}.json: "${key}" has no "${key}.${form}"`);
      }
    }
  });
  test(`${folder}: every plural form belongs to a key of its own language and to a form that language has`, () => {
    for (const lang of Object.keys(LANGUAGES) as Language[]) {
      const w = words(folder, lang);
      const forms = new Set(["zero", "one", "two", "few", "many"].filter((f) => (new Intl.PluralRules(lang === "ku" ? "ckb" : lang)
        .resolvedOptions().pluralCategories as string[]).includes(f)));
      for (const key of Object.keys(w)) {
        const m = key.match(/^(.+)\.(zero|one|two|few|many)$/);
        if (!m || !(m[1] in w)) continue;
        assert.ok(forms.has(m[2]), `${folder}/i18n/${lang}.json: "${key}" is a form ${lang} never picks`);
      }
    }
  });
}
