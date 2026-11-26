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
    const files = globSync(`${folder}/*.json`).map((f) => f.slice(folder.length + 1, -5)).sort();
    assert.deepEqual(files, Object.keys(LANGUAGES).sort(), "exactly en, ar, syr, ku");
    const keys = (lang: string) => Object.keys(JSON.parse(readFileSync(`${folder}/${lang}.json`, "utf8"))).sort();
    for (const lang of Object.keys(LANGUAGES)) {
      assert.ok(existsSync(`${folder}/${lang}.json`));
      assert.deepEqual(keys(lang), keys("en"), `${folder}/${lang}.json has different keys than en.json`);
      for (const [k, v] of Object.entries(JSON.parse(readFileSync(`${folder}/${lang}.json`, "utf8"))))
        assert.ok(typeof v === "string" && v.trim(), `${folder}/${lang}.json: "${k}" is empty`);
    }
  });
}
