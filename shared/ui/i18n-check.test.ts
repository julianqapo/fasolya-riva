// shared/ui/i18n-check.test.ts — every i18n/ folder in the repo has the four language files, each with exactly the
// same keys and no empty text (CLAUDE.md section 6: "a key missing in any language is a bug"). Finds every folder by
// itself, so a new page's translations are covered without editing this file.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync, existsSync } from "node:fs";
import { dirname } from "node:path";
import { LANGUAGES } from "./i18n.ts";

const folders = globSync("{apps,shared}/**/i18n/*.json").map(dirname).filter((d, i, a) => a.indexOf(d) === i);

test("the shared words are found", () => assert.ok(folders.includes("shared/ui/i18n")));

for (const folder of folders) {
  test(`${folder}: one file per language, the same keys in each, no empty text`, () => {
    const files = globSync("*.json", { cwd: folder }).map((f) => f.slice(0, -5)).sort();   // cwd: a [slug] folder's brackets are not a pattern
    assert.deepEqual(files, Object.keys(LANGUAGES).sort(), "exactly en, ar, syr, ku");
    // a plural form ("legend.few") is the language's own: Arabic has five, English one, Kurdish none (plural-check.test.ts)
    const keys = (lang: string) => {
      const all = Object.keys(JSON.parse(readFileSync(`${folder}/${lang}.json`, "utf8")));
      return all.filter((k) => !(/\.(zero|one|two|few|many)$/.test(k) && all.includes(k.replace(/\.[a-z]+$/, "")))).sort();
    };
    for (const lang of Object.keys(LANGUAGES)) {
      assert.ok(existsSync(`${folder}/${lang}.json`));
      assert.deepEqual(keys(lang), keys("en"), `${folder}/${lang}.json has different keys than en.json`);
      for (const [k, v] of Object.entries(JSON.parse(readFileSync(`${folder}/${lang}.json`, "utf8"))))
        assert.ok(typeof v === "string" && v.trim(), `${folder}/${lang}.json: "${k}" is empty`);
    }
  });
}

// Every word a page asks for by its literal key exists in that page's words or the shared ones, or as a business-type key
// (t("place") finds place.restaurant: CLAUDE.md, Business types). Why: the languages are checked against each other, but a
// key removed from all four (or never added) passed every check and showed on screen as its raw name.
test("every literal t(\"…\") key of a page exists", () => {
  const shared = new Set(Object.keys(JSON.parse(readFileSync("shared/ui/i18n/en.json", "utf8"))));
  for (const file of globSync("apps/*/app/**/i18n/en.json")) {
    const page = dirname(dirname(file));
    // a customer or admin page also speaks with its app's own words (apps/<app>/app/i18n, added by withFrame or withApp)
    const own = page.match(/^apps\/(customer|admin)\//)?.[1];
    const app = own ? Object.keys(JSON.parse(readFileSync(`apps/${own}/app/i18n/en.json`, "utf8"))) : [];
    const keys = new Set([...Object.keys(JSON.parse(readFileSync(file, "utf8"))), ...shared, ...app]);
    const typed = (k: string) => [...keys].some((x) => x.startsWith(`${k}.`) && ["restaurant", "hotel", "clinic", "retailer"].includes(x.slice(k.length + 1)));
    for (const src of globSync("*.{ts,tsx}", { cwd: page }).map((f) => `${page}/${f}`)) {
      for (const m of readFileSync(src, "utf8").matchAll(/\bt\(\s*"([^"]+)"/g)) {
        assert.ok(keys.has(m[1]) || typed(m[1]), `${src}: t("${m[1]}") has no word in ${file} or the shared words`);
      }
    }
  }
});
