// apps/customer/app/places/places.test.ts — Places says it when the next 30 places did not come, where the customer is looking (the end
// of the list), and asks again only when told to. Why: on a weak signal the end of the list asked over and over, and the
// message stood far above, at the top, out of view.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (f: string) => readFileSync(new URL(f, import.meta.url), "utf8");

test("guard: a failed next page has its own line and Try again at the end of the list, and stops asking by itself", () => {
  assert.match(read("./places.logic.ts"), /\(offset \? setMoreError : setError\)/);
  const list = read("./places.sections.tsx");
  assert.ok(list.indexOf("s.moreError && <Failure") > list.indexOf("s.list.map("), "under the places");
  assert.match(list, /s\.hasMore && !s\.moreError && <MoreWhenSeen/);
  assert.match(list, /return \(\) => io\.disconnect\(\)/);
});
test("the search box's help says it finds places by city, in every language", () => {
  const CITY = { en: /city/, ar: /مدينت/, syr: /ܡܕܝܢܬ/, ku: /شار/ };
  for (const [lang, word] of Object.entries(CITY)) assert.match(JSON.parse(read(`./i18n/${lang}.json`))["help.search.summary"], word, lang);
});
