// shared/ui/log-words.test.ts — how a change-history row's raw values read (shared/ui/log-words.ts), and the guard that every
// table a database function writes to the change history (fn_log) has its words, in every language, so nobody ever reads a
// raw name such as "product img" (the Change history page and the switched-off shop PC's list both use them).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fieldWords, valueText, TABLES } from "./log-words.ts";

const root = join(new URL(".", import.meta.url).pathname, "../..");

test("values read as words, never a raw row", () => {
  assert.equal(fieldWords("id_currency"), "currency");
  assert.equal(valueText(true, "Yes", "No", "—"), "Yes");
  assert.equal(valueText(null, "Yes", "No", "—"), "—");
  assert.equal(valueText({ en: "Kebab", ar: "كباب" }, "Yes", "No", "—"), "Kebab, كباب");
  assert.equal(valueText({ id: 1, inner: { a: 1 } }, "Yes", "No", "—"), "1");
  assert.equal(valueText({ en: "", ar: "Kebab", syr: "" }, "Yes", "No", "—"), "Kebab");
});

test("every table the change history can hold has its words, in every language", () => {
  const logged = new Set<string>();
  for (const dir of ["sql/rpc", "sql/triggers"]) {
    for (const f of readdirSync(join(root, dir))) {
      for (const m of readFileSync(join(root, dir, f), "utf8").matchAll(/fn_log\([^,]+,\s*'([a-z_]+)'/g)) logged.add(m[1]);
    }
  }
  assert.ok(logged.size > 10, "the fn_log calls were found");
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const words = JSON.parse(readFileSync(join(root, "shared/ui/i18n", `${lang}.json`), "utf8"));
    for (const t of logged) {
      assert.ok(TABLES.includes(t), `${t} is not in TABLES (shared/ui/log-words.ts)`);
      assert.ok(words[`table.${t}`], `${lang}.json has no words for table.${t}`);
    }
  }
});
